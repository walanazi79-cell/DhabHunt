import AudioToolbox
import Combine
import Foundation
import SceneKit
import UIKit

/// Owns the SceneKit scene, the game loop and all HUD state.
///
/// Version 2 is a free-roam open world: a large desert map with a village,
/// an oasis, dunes, mountains and roads. There is no round timer; the
/// player explores, hunts dhabs, earns coins and levels up.
///
/// The renderer delegate callback runs on the render thread, so every
/// @Published change is bounced to the main queue. UI actions only set
/// flags / phase; the actual world mutation happens in the update loop.
final class GameController: NSObject, ObservableObject, SCNSceneRendererDelegate {

    // MARK: Published HUD state (main thread)

    @Published var phase: GamePhase = .ready
    @Published var score = 0
    @Published var caught = 0
    @Published var coins = 0
    @Published var level = 1
    @Published var combo = 0
    @Published var bestScore = 0
    @Published var catchMessage = ""
    @Published var catchMessageID = 0
    @Published var zoneName = ""
    @Published var zoneMessageID = 0
    @Published var speedLevel = 0
    @Published var netLevel = 0
    @Published var sprintLevel = 0
    @Published var isSprinting = false
    @Published var inVehicle = false
    @Published var vehicleName = ""
    @Published var speedKmh = 0
    @Published var fuelPercent = 100
    @Published var weaponName = "شبكة"
    @Published var ammoText = ""
    @Published var missionTitle = ""
    @Published var missionProgress = ""
    @Published var wantedStars = 0
    @Published var nearVehicleName = ""
    @Published var sniperUnlocked = false

    // Minimap state, refreshed a few times per second.
    @Published var mapPlayerX: Float = 0
    @Published var mapPlayerZ: Float = 70
    @Published var mapHeading: Float = 0
    @Published var mapDhabs: [MapDot] = []

    // MARK: Scene graph

    let scene = SCNScene()
    var cameraNode = SCNNode()
    var sunNode = SCNNode()
    var playerNode = SCNNode()
    var netNode = SCNNode()
    var markerNode = SCNNode()
    var dustSystem: SCNParticleSystem?
    var leftLeg = SCNNode()
    var rightLeg = SCNNode()
    var leftArm = SCNNode()
    var rightArm = SCNNode()
    var burrowPositions: [SCNVector3] = []
    var obstacles: [Obstacle] = []
    var vehicles: [Vehicle] = []
    var vehicleDust: [ObjectIdentifier: SCNParticleSystem] = [:]
    var wantedTargets: [WantedTarget] = []
    var policeVehicle: Vehicle?
    var policeLightRed: SCNNode?
    var policeLightBlue: SCNNode?
    var missionBeacon = SCNNode()
    var rifleNode = SCNNode()
    var sniperNode = SCNNode()
    var ambientNode = SCNNode()

    /// Half-extent of the playable square world (world is 380 x 380).
    let worldHalf: Float = 190

    let zones: [Zone] = [
        Zone(name: "القرية", center: SCNVector3(0, 0, 70), radius: 42),
        Zone(name: "الواحة", center: SCNVector3(-100, 0, -75), radius: 40),
        Zone(name: "الكثبان الذهبية", center: SCNVector3(115, 0, -55), radius: 62),
        Zone(name: "الجبال الشمالية", center: SCNVector3(0, 0, -150), radius: 55),
        Zone(name: "الهضاب الصخرية", center: SCNVector3(110, 0, 120), radius: 48),
        Zone(name: "المخيم", center: SCNVector3(-20, 0, 126), radius: 26)
    ]

    // MARK: Internal game state (render thread unless noted)

    private var phaseInternal: GamePhase = .ready
    private var dhabs: [Dhab] = []
    private var lastTime: TimeInterval = 0
    private var scoreValue = 0
    private var caughtValue = 0
    private var coinsValue = 0
    private var levelValue = 1
    private var comboCount = 0
    private var comboTimer: Float = 0
    private var catchCooldown: Float = 0
    private var netAnimTimer: Float = 0
    private var spawnTimer: Float = 0
    private var walkCycle: Float = 0
    private var playerHeading: Float = Float.pi
    private var pendingCatch = false
    private var pendingReset = false
    private var mapTimer: Float = 0
    private var currentZoneName = ""
    private var floatingTexts: [(node: SCNNode, age: Float)] = []
    private var elapsed: Float = 0

    /// Set from the joystick on the main thread; read in the update loop.
    var moveVector = CGPoint.zero
    /// Camera orbit, set from drag gestures on the main thread.
    var cameraYaw: Float = Float.pi
    var cameraPitch: Float = 0.42
    /// Sprint toggle from the UI.
    var sprintRequested = false
    /// Driving inputs from hold-buttons on the UI.
    var gasPressed = false
    var brakePressed = false
    var steerLeftPressed = false
    var steerRightPressed = false
    var handbrakePressed = false

    // Vehicles / weapons / missions state
    var activeVehicle: Vehicle?
    var weapon: WeaponKind = .net
    var ammoRifle = 30
    var ammoSniper = 5
    var reloadTimer: Float = 0
    var fireCooldown: Float = 0
    var fuel: Float = 100
    var wantedLevel = 0
    var wantedDecayTimer: Float = 0
    var policeCooldown: Float = 0
    var missionIndex = 0
    var missionCount = 0
    var missionTarget: SCNVector3?
    var missionWanted: WantedTarget?
    var dayTime: Float = 0.32
    var tracers: [(node: SCNNode, age: Float)] = []
    var cameraShake: Float = 0

    private let bestScoreKey = "dhabHuntBestScore"

    override init() {
        super.init()
        bestScore = UserDefaults.standard.integer(forKey: bestScoreKey)
        buildScene()
        resetWorld()
        updateCamera(dt: 0, snap: true)
    }

    // MARK: - Derived values

    private var walkSpeed: Float {
        return 6.4 + Float(speedLevel) * 0.7
    }

    private var sprintSpeed: Float {
        return 11.5 + Float(sprintLevel) * 1.1 + Float(speedLevel) * 0.4
    }

    private var netRange: Float {
        return 3.6 + Float(netLevel) * 0.6
    }

    private var desiredDhabCount: Int {
        return min(10 + levelValue, 16)
    }

    func upgradeCost(forLevel current: Int) -> Int {
        return 60 + current * 50
    }

    // MARK: - UI actions (main thread)

    func startGame() {
        pendingReset = true
        setPhase(.playing)
    }

    func togglePause() {
        if phaseInternal == .playing {
            setPhase(.paused)
        } else if phaseInternal == .paused {
            setPhase(.playing)
        }
    }

    func restart() {
        pendingReset = true
        setPhase(.playing)
    }

    func attemptCatch() {
        guard phaseInternal == .playing else { return }
        pendingCatch = true
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
    }

    func setSprinting(_ on: Bool) {
        sprintRequested = on
        DispatchQueue.main.async {
            self.isSprinting = on
        }
    }

    func buySpeedUpgrade() {
        let cost = upgradeCost(forLevel: speedLevel)
        guard coinsValue >= cost else { return }
        coinsValue -= cost
        DispatchQueue.main.async {
            self.coins = self.coinsValue
            self.speedLevel += 1
        }
        playSound(1103)
    }

    func buyNetUpgrade() {
        let cost = upgradeCost(forLevel: netLevel)
        guard coinsValue >= cost else { return }
        coinsValue -= cost
        DispatchQueue.main.async {
            self.coins = self.coinsValue
            self.netLevel += 1
        }
        playSound(1103)
    }

    func buySprintUpgrade() {
        let cost = upgradeCost(forLevel: sprintLevel)
        guard coinsValue >= cost else { return }
        coinsValue -= cost
        DispatchQueue.main.async {
            self.coins = self.coinsValue
            self.sprintLevel += 1
        }
        playSound(1103)
    }

    private func setPhase(_ newPhase: GamePhase) {
        phaseInternal = newPhase
        DispatchQueue.main.async {
            self.phase = newPhase
        }
    }

    // MARK: - World reset / spawning

    private func resetWorld() {
        for dhab in dhabs {
            dhab.node.removeFromParentNode()
        }
        dhabs.removeAll()
        for floating in floatingTexts {
            floating.node.removeFromParentNode()
        }
        floatingTexts.removeAll()

        scoreValue = 0
        caughtValue = 0
        levelValue = 1
        comboCount = 0
        comboTimer = 0
        catchCooldown = 0
        netAnimTimer = 0
        spawnTimer = 0
        currentZoneName = ""
        activeVehicle = nil
        playerNode.isHidden = false
        weapon = .net
        ammoRifle = 30
        ammoSniper = 5
        fuel = 100
        wantedLevel = 0
        missionIndex = 0
        setupMission()
        updateWeaponVisibility()
        playerNode.position = SCNVector3(0, 0, 70)
        playerHeading = Float.pi
        playerNode.rotation = SCNVector4(0, 1, 0, playerHeading)
        cameraYaw = Float.pi
        cameraPitch = 0.42

        for _ in 0..<desiredDhabCount {
            spawnDhab()
        }
        publishHUD()
        publishMap()
    }

    private func spawnDhab() {
        let golden = Float.random(in: 0...1) < 0.07
        let scale = golden ? Float.random(in: 1.05...1.3) : Float.random(in: 1.0...1.65)
        let parts = makeDhabNode(golden: golden)
        parts.node.scale = SCNVector3(scale, scale, scale)

        // Spawn in a ring around the player, inside the world, off the road.
        var position = SCNVector3(playerNode.position.x + 30, 0, playerNode.position.z + 30)
        for _ in 0..<16 {
            let angle = Float.random(in: 0...(Float.pi * 2))
            let radius = Float.random(in: 26...78)
            let candidate = SCNVector3(playerNode.position.x + sinf(angle) * radius, 0,
                                       playerNode.position.z + cosf(angle) * radius)
            if abs(candidate.x) < worldHalf - 8 && abs(candidate.z) < worldHalf - 8
                && abs(candidate.x) > 7 {
                position = candidate
                break
            }
        }
        position.x = min(max(position.x, -worldHalf + 8), worldHalf - 8)
        position.z = min(max(position.z, -worldHalf + 8), worldHalf - 8)
        parts.node.position = position

        let speedBoost = Float(levelValue - 1) * 0.3
        let dhab = Dhab(
            node: parts.node,
            legs: parts.legs,
            tail: parts.tail,
            wanderSpeed: Float.random(in: 1.2...2.1),
            fleeSpeed: Float.random(in: 5.4...7.0) + speedBoost + (golden ? 0.9 : 0),
            value: golden ? 300 : Int(70 - scale * 24) + Int.random(in: 0...15),
            isGolden: golden,
            target: randomWanderTarget(near: position)
        )
        dhab.wanderTimer = Float.random(in: 1...4)
        dhabs.append(dhab)
        scene.rootNode.addChildNode(parts.node)
    }

    private func randomWanderTarget(near position: SCNVector3) -> SCNVector3 {
        let angle = Float.random(in: 0...(Float.pi * 2))
        let radius = Float.random(in: 5...18)
        var target = SCNVector3(position.x + sinf(angle) * radius, 0,
                                position.z + cosf(angle) * radius)
        target.x = min(max(target.x, -worldHalf + 6), worldHalf - 6)
        target.z = min(max(target.z, -worldHalf + 6), worldHalf - 6)
        return target
    }

    private func nearestBurrow(to position: SCNVector3) -> SCNVector3 {
        var best = burrowPositions.first ?? SCNVector3(0, 0, 0)
        var bestDistance = Float.greatestFiniteMagnitude
        for burrow in burrowPositions {
            let distance = position.distanceXZ(to: burrow)
            if distance < bestDistance {
                bestDistance = distance
                best = burrow
            }
        }
        return best
    }

    // MARK: - Game loop

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let dt: Float
        if lastTime == 0 {
            dt = 0
        } else {
            dt = min(Float(time - lastTime), 0.05)
        }
        lastTime = time
        if dt <= 0 {
            return
        }
        elapsed += dt

        if pendingReset {
            pendingReset = false
            resetWorld()
            updateCamera(dt: 0, snap: true)
        }

        if phaseInternal == .playing {
            updateGame(dt: dt)
        } else {
            updateDhabs(dt: dt, passive: true)
            animatePlayer(dt: dt, speedFactor: 0)
            dustSystem?.birthRate = 0
        }

        updateNetAnimation(dt: dt)
        updateTraffic(dt: dt)
        updateWantedTargets(dt: dt)
        updatePolice(dt: dt)
        updateDayNight(dt: dt)
        updateTracers(dt: dt)
        if fireCooldown > 0 { fireCooldown -= dt }
        if reloadTimer > 0 {
            reloadTimer -= dt
            if reloadTimer <= 0 { finishReload() }
        }
        updateMarker()
        updateFloatingTexts(dt: dt)
        updateCamera(dt: dt, snap: false)
        updateSunShadow()
    }

    private func updateGame(dt: Float) {
        if comboTimer > 0 {
            comboTimer -= dt
            if comboTimer <= 0 {
                comboCount = 0
                publishHUD()
            }
        }
        if catchCooldown > 0 {
            catchCooldown -= dt
        }

        if activeVehicle != nil {
            updateDriving(dt: dt)
        } else {
            updatePlayerMovement(dt: dt)
        }
        updateDhabs(dt: dt, passive: false)
        checkMissionArrival()
        updateWantedDecay(dt: dt)
        updateZone()

        if pendingCatch {
            pendingCatch = false
            if weapon == .net {
                processCatch()
            } else {
                fireWeapon()
            }
        }

        // Keep the world populated around the player; recycle far dhabs.
        spawnTimer -= dt
        if spawnTimer <= 0 {
            spawnTimer = 0.8
            var far: [Dhab] = []
            for dhab in dhabs {
                if dhab.node.position.distanceXZ(to: playerNode.position) > 150 {
                    far.append(dhab)
                }
            }
            for dhab in far {
                dhab.node.removeFromParentNode()
                if let index = dhabs.firstIndex(where: { $0 === dhab }) {
                    dhabs.remove(at: index)
                }
            }
            while dhabs.count < desiredDhabCount {
                spawnDhab()
            }
        }

        mapTimer -= dt
        if mapTimer <= 0 {
            mapTimer = 0.18
            publishMap()
        }
    }

    private func updateZone() {
        var found = "البر المفتوح"
        for zone in zones {
            if playerNode.position.distanceXZ(to: zone.center) < zone.radius {
                found = zone.name
                break
            }
        }
        if found != currentZoneName {
            currentZoneName = found
            DispatchQueue.main.async {
                self.zoneName = found
                self.zoneMessageID += 1
            }
        }
    }

    // MARK: Player movement & animation

    private func updatePlayerMovement(dt: Float) {
        let input = moveVector
        let forwardInput = Float(-input.y)
        let rightInput = Float(input.x)
        let magnitude = sqrtf(forwardInput * forwardInput + rightInput * rightInput)

        if magnitude < 0.12 {
            animatePlayer(dt: dt, speedFactor: 0)
            dustSystem?.birthRate = 0
            return
        }

        let forward = SCNVector3(sinf(cameraYaw), 0, cosf(cameraYaw))
        let right = SCNVector3(-cosf(cameraYaw), 0, sinf(cameraYaw))
        let direction = SCNVector3(
            forward.x * forwardInput + right.x * rightInput,
            0,
            forward.z * forwardInput + right.z * rightInput
        ).normalizedXZ

        let sprinting = sprintRequested || magnitude > 0.92
        let topSpeed = sprinting ? sprintSpeed : walkSpeed
        let speed = topSpeed * min(magnitude, 1)
        var newPosition = SCNVector3(
            playerNode.position.x + direction.x * speed * dt,
            0,
            playerNode.position.z + direction.z * speed * dt
        )
        newPosition.x = min(max(newPosition.x, -worldHalf + 3), worldHalf - 3)
        newPosition.z = min(max(newPosition.z, -worldHalf + 3), worldHalf - 3)

        // Push the player out of solid obstacles (houses, trees, pond...).
        for obstacle in obstacles {
            let dx = newPosition.x - obstacle.x
            let dz = newPosition.z - obstacle.z
            let distSq = dx * dx + dz * dz
            let minDist = obstacle.radius + 0.55
            if distSq < minDist * minDist && distSq > 0.0001 {
                let dist = sqrtf(distSq)
                newPosition.x = obstacle.x + dx / dist * minDist
                newPosition.z = obstacle.z + dz / dist * minDist
            }
        }
        playerNode.position = newPosition

        let targetHeading = atan2f(direction.x, direction.z)
        playerHeading = lerpAngle(from: playerHeading, to: targetHeading, factor: min(1, dt * 11))
        playerNode.rotation = SCNVector4(0, 1, 0, playerHeading)

        animatePlayer(dt: dt, speedFactor: sprinting ? 1.7 : 1.0)
        dustSystem?.birthRate = sprinting ? 42 : 18
    }

    private func animatePlayer(dt: Float, speedFactor: Float) {
        if speedFactor > 0 {
            walkCycle += dt * 10.5 * speedFactor
        } else {
            walkCycle += dt * 2
        }
        let swing: Float = speedFactor > 0 ? 0.8 : 0.05
        let phase = sinf(walkCycle)
        leftLeg.rotation = SCNVector4(1, 0, 0, phase * swing)
        rightLeg.rotation = SCNVector4(1, 0, 0, -phase * swing)
        leftArm.rotation = SCNVector4(1, 0, 0, -phase * swing * 0.75)
        // Right arm holds the net forward; small counter-swing only.
        rightArm.rotation = SCNVector4(1, 0, 0, -0.85 + phase * swing * 0.25)
        playerNode.position.y = speedFactor > 0 ? abs(cosf(walkCycle)) * 0.1 : sinf(walkCycle) * 0.02
    }

    private func updateNetAnimation(dt: Float) {
        if netAnimTimer > 0 {
            netAnimTimer -= dt
            let progress = 1 - max(netAnimTimer, 0) / 0.35
            let swing = sinf(progress * Float.pi)
            netNode.rotation = SCNVector4(1, 0, 0, -swing * 1.2)
            netNode.position.y = 1.3 - swing * 0.6
        } else {
            netNode.rotation = SCNVector4(1, 0, 0, 0)
            netNode.position.y = 1.3
        }
    }

    // MARK: Dhab behaviour

    private func updateDhabs(dt: Float, passive: Bool) {
        var escaped: [Dhab] = []

        for dhab in dhabs {
            let position = dhab.node.position
            let distanceToPlayer = position.distanceXZ(to: playerNode.position)

            if !passive && !dhab.isFleeing && distanceToPlayer < 9.5 {
                dhab.isFleeing = true
                dhab.target = nearestBurrow(to: position)
            }

            var speed = dhab.wanderSpeed
            if dhab.isFleeing && !passive {
                speed = dhab.fleeSpeed
                if distanceToPlayer > 20 {
                    dhab.isFleeing = false
                    dhab.target = randomWanderTarget(near: position)
                    dhab.wanderTimer = Float.random(in: 1...3)
                }
            }

            let toTarget = SCNVector3(dhab.target.x - position.x, 0, dhab.target.z - position.z)
            let distanceToTarget = toTarget.lengthXZ

            if dhab.isFleeing && !passive && distanceToTarget < 1.5 {
                escaped.append(dhab)
                continue
            }

            if distanceToTarget < 0.7 {
                dhab.wanderTimer -= dt
                if dhab.wanderTimer <= 0 {
                    dhab.target = randomWanderTarget(near: position)
                    dhab.wanderTimer = Float.random(in: 1.5...4.5)
                }
                animateDhab(dhab, dt: dt, speedFactor: 0.25)
                continue
            }

            let direction = toTarget.normalizedXZ
            dhab.node.position = SCNVector3(
                position.x + direction.x * speed * dt,
                0,
                position.z + direction.z * speed * dt
            )
            let heading = atan2f(direction.x, direction.z)
            let sign: Float = dhab.node.rotation.y < 0 ? -1 : 1
            let current: Float = dhab.node.rotation.w * sign
            let smoothed = lerpAngle(from: current, to: heading, factor: min(1, dt * 6))
            dhab.node.rotation = SCNVector4(0, 1, 0, smoothed)
            animateDhab(dhab, dt: dt, speedFactor: dhab.isFleeing ? 2.3 : 1)
        }

        for dhab in escaped {
            dhab.node.removeFromParentNode()
            if let index = dhabs.firstIndex(where: { $0 === dhab }) {
                dhabs.remove(at: index)
            }
            showMessage("هرب الضب إلى الجحر!")
            playSound(1053)
        }
    }

    private func animateDhab(_ dhab: Dhab, dt: Float, speedFactor: Float) {
        dhab.animPhase += dt * 9.5 * speedFactor
        let wiggle = sinf(dhab.animPhase)
        for (index, leg) in dhab.legs.enumerated() {
            let sign: Float = index % 2 == 0 ? 1 : -1
            leg.rotation = SCNVector4(1, 0, 0, wiggle * sign * 0.6 * speedFactor)
        }
        dhab.tail.rotation = SCNVector4(0, 1, 0, sinf(dhab.animPhase * 0.7) * 0.3)
        dhab.node.position.y = abs(sinf(dhab.animPhase)) * 0.06 * speedFactor
    }

    // MARK: Catching

    private func processCatch() {
        guard catchCooldown <= 0 else { return }
        catchCooldown = 0.5
        netAnimTimer = 0.35

        let playerPosition = playerNode.position
        let facing = SCNVector3(sinf(playerHeading), 0, cosf(playerHeading))

        var best: Dhab?
        var bestDistance = Float.greatestFiniteMagnitude
        for dhab in dhabs {
            let offset = SCNVector3(dhab.node.position.x - playerPosition.x,
                                    0,
                                    dhab.node.position.z - playerPosition.z)
            let distance = offset.lengthXZ
            if distance > netRange {
                continue
            }
            let direction = offset.normalizedXZ
            let dot = direction.x * facing.x + direction.z * facing.z
            if distance > 1.7 && dot < 0.05 {
                continue
            }
            if distance < bestDistance {
                bestDistance = distance
                best = dhab
            }
        }

        guard let caughtDhab = best else {
            playSound(1105)
            return
        }

        let catchPosition = caughtDhab.node.position
        caughtDhab.node.removeFromParentNode()
        if let index = dhabs.firstIndex(where: { $0 === caughtDhab }) {
            dhabs.remove(at: index)
        }

        if comboTimer > 0 {
            comboCount += 1
        } else {
            comboCount = 1
        }
        comboTimer = 6
        let bonus = (comboCount - 1) * 12
        let earned = caughtDhab.value + bonus

        scoreValue += earned
        coinsValue += earned / 2
        caughtValue += 1

        if scoreValue > bestScore {
            let newBest = scoreValue
            UserDefaults.standard.set(newBest, forKey: bestScoreKey)
            DispatchQueue.main.async {
                self.bestScore = newBest
            }
        }

        spawnFloatingText("+\(earned)", at: catchPosition,
                          golden: caughtDhab.isGolden)

        let newLevel = 1 + caughtValue / 5
        if newLevel > levelValue {
            levelValue = newLevel
            showMessage("مستوى جديد: \(newLevel)!")
        } else if caughtDhab.isGolden {
            showMessage("ضب ذهبي! +\(earned)")
        } else if comboCount > 1 {
            showMessage("كومبو ×\(comboCount)  +\(earned)")
        } else {
            showMessage("+\(earned)")
        }

        playSound(1103)
        DispatchQueue.main.async {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
        missionDhabCaught()
        publishHUD()
        publishMap()
    }

    private func spawnFloatingText(_ text: String, at position: SCNVector3, golden: Bool) {
        let size = CGSize(width: 256, height: 112)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { _ in
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 64, weight: .heavy),
                .foregroundColor: golden ? UIColor.systemYellow : UIColor.white,
                .strokeColor: UIColor.black.withAlphaComponent(0.65),
                .strokeWidth: -4.0
            ]
            let textSize = (text as NSString).size(withAttributes: attributes)
            (text as NSString).draw(
                at: CGPoint(x: (size.width - textSize.width) / 2,
                            y: (size.height - textSize.height) / 2),
                withAttributes: attributes
            )
        }
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = image
        material.isDoubleSided = true
        let node = SCNNode(geometry: SCNPlane(width: 2.4, height: 1.05))
        node.geometry?.materials = [material]
        node.position = SCNVector3(position.x, 2.2, position.z)
        node.castsShadow = false
        scene.rootNode.addChildNode(node)
        floatingTexts.append((node: node, age: 0))
    }

    private func updateFloatingTexts(dt: Float) {
        var finished: [Int] = []
        for index in floatingTexts.indices {
            floatingTexts[index].age += dt
            let age = floatingTexts[index].age
            floatingTexts[index].node.position.y += dt * 1.6
            floatingTexts[index].node.opacity = CGFloat(max(0, 1 - age / 1.15))
            // Always face the camera (billboard around Y only, no roll).
            let node = floatingTexts[index].node
            let dx = cameraNode.position.x - node.position.x
            let dz = cameraNode.position.z - node.position.z
            node.rotation = SCNVector4(0, 1, 0, atan2f(dx, dz))
            if age > 1.15 {
                finished.append(index)
            }
        }
        for index in finished.reversed() {
            floatingTexts[index].node.removeFromParentNode()
            floatingTexts.remove(at: index)
        }
    }

    // MARK: Marker, camera, sun

    private func updateMarker() {
        var nearest: Dhab?
        var bestDistance = Float.greatestFiniteMagnitude
        for dhab in dhabs {
            let distance = dhab.node.position.distanceXZ(to: playerNode.position)
            if distance < bestDistance {
                bestDistance = distance
                nearest = dhab
            }
        }
        guard let target = nearest, phaseInternal == .playing else {
            markerNode.isHidden = true
            return
        }
        markerNode.isHidden = false
        let bounce = abs(sinf(elapsed * 3.2)) * 0.45
        markerNode.position = SCNVector3(target.node.position.x,
                                         3.1 + bounce,
                                         target.node.position.z)
        markerNode.rotation = SCNVector4(0, 1, 0, elapsed * 2.2)
    }

    /// Third-person camera locked behind the player. The up vector is
    /// always world +Y, so the horizon can never tilt or roll.
    private func updateCamera(dt: Float, snap: Bool) {
        let pitch = min(max(cameraPitch, 0.16), 0.95)
        let speedFactor: Float = activeVehicle.map { min(abs($0.speed) / 42, 1) } ?? 0
        let distance: Float = activeVehicle == nil ? 12.5 : 13.5 + speedFactor * 4.5
        cameraNode.camera?.fieldOfView = CGFloat(60 + speedFactor * 9)
        let horizontal = cosf(pitch) * distance
        let height = sinf(pitch) * distance + 1.2
        let forward = SCNVector3(sinf(cameraYaw), 0, cosf(cameraYaw))
        let focus = activeVehicle?.node.position ?? playerNode.position
        let shakeX = cameraShake > 0 ? Float.random(in: -cameraShake...cameraShake) : 0
        let shakeY = cameraShake > 0 ? Float.random(in: -cameraShake...cameraShake) * 0.6 : 0
        if cameraShake > 0 { cameraShake = max(0, cameraShake - dt * 1.4) }
        let desired = SCNVector3(
            focus.x - forward.x * horizontal + shakeX,
            height + shakeY,
            focus.z - forward.z * horizontal
        )
        if snap || dt <= 0 {
            cameraNode.position = desired
        } else {
            let factor = min(1, dt * 6)
            cameraNode.position = SCNVector3(
                cameraNode.position.x + (desired.x - cameraNode.position.x) * factor,
                cameraNode.position.y + (desired.y - cameraNode.position.y) * factor,
                cameraNode.position.z + (desired.z - cameraNode.position.z) * factor
            )
        }
        cameraNode.look(
            at: SCNVector3(focus.x, activeVehicle == nil ? 2.0 : 1.7, focus.z),
            up: SCNVector3(0, 1, 0),
            localFront: SCNVector3(0, 0, -1)
        )
    }

    /// Keep the shadow camera centred near the player in the big world.
    private func updateSunShadow() {
        sunNode.position = SCNVector3(playerNode.position.x + 45, 70,
                                      playerNode.position.z + 30)
        sunNode.look(at: playerNode.position,
                     up: SCNVector3(0, 1, 0),
                     localFront: SCNVector3(0, 0, -1))
    }

    // MARK: Helpers

    private func lerpAngle(from: Float, to: Float, factor: Float) -> Float {
        var delta = to - from
        while delta > Float.pi { delta -= Float.pi * 2 }
        while delta < -Float.pi { delta += Float.pi * 2 }
        return from + delta * factor
    }

    private func showMessage(_ message: String) {
        DispatchQueue.main.async {
            self.catchMessage = message
            self.catchMessageID += 1
        }
    }

    private func publishHUD() {
        let snapshotScore = scoreValue
        let snapshotCaught = caughtValue
        let snapshotCoins = coinsValue
        let snapshotLevel = levelValue
        let snapshotCombo = comboCount
        DispatchQueue.main.async {
            self.score = snapshotScore
            self.caught = snapshotCaught
            self.coins = snapshotCoins
            self.level = snapshotLevel
            self.combo = snapshotCombo
        }
    }

    private func publishMap() {
        let px = playerNode.position.x
        let pz = playerNode.position.z
        let heading = playerHeading
        var dots: [MapDot] = []
        for (index, dhab) in dhabs.enumerated() {
            dots.append(MapDot(id: index,
                               x: dhab.node.position.x,
                               z: dhab.node.position.z,
                               isGolden: dhab.isGolden))
        }
        let nearName = self.activeVehicle == nil ? (self.nearestVehicle()?.name ?? "") : ""
        DispatchQueue.main.async {
            self.nearVehicleName = nearName
            self.mapPlayerX = px
            self.mapPlayerZ = pz
            self.mapHeading = heading
            self.mapDhabs = dots
        }
    }

    private func playSound(_ soundID: SystemSoundID) {
        AudioServicesPlaySystemSound(soundID)
    }
}

// MARK: - Vehicles, weapons, missions, police, day/night

extension GameController {

    // MARK: Entering / exiting

    func nearestVehicle() -> Vehicle? {
        var best: Vehicle?
        var bestDistance: Float = 5.2
        for vehicle in vehicles where !vehicle.isTraffic && vehicle !== policeVehicle {
            let distance = vehicle.node.position.distanceXZ(to: playerNode.position)
            if distance < bestDistance {
                bestDistance = distance
                best = vehicle
            }
        }
        return best
    }

    func toggleVehicle() {
        if let vehicle = activeVehicle {
            // Step out beside the car.
            let side = SCNVector3(-cosf(vehicle.heading), 0, sinf(vehicle.heading))
            playerNode.position = SCNVector3(vehicle.node.position.x + side.x * 2.6, 0,
                                             vehicle.node.position.z + side.z * 2.6)
            playerNode.isHidden = false
            vehicle.speed = 0
            vehicle.velocity = SCNVector3(0, 0, 0)
            vehicleDust[ObjectIdentifier(vehicle)]?.birthRate = 0
            activeVehicle = nil
            playSound(1104)
            publishDrivingHUD()
            return
        }
        guard let vehicle = nearestVehicle() else { return }
        activeVehicle = vehicle
        playerNode.isHidden = true
        cameraYaw = vehicle.heading
        playSound(1103)
        showMessage(vehicle.name)
        publishDrivingHUD()
    }

    func publishDrivingHUD() {
        let inCar = activeVehicle != nil
        let name = activeVehicle?.name ?? ""
        let kmh = activeVehicle.map { Int(abs($0.speed) * 3.6) } ?? 0
        let fuelNow = Int(fuel)
        let near = inCar ? "" : (nearestVehicle()?.name ?? "")
        DispatchQueue.main.async {
            self.inVehicle = inCar
            self.vehicleName = name
            self.speedKmh = kmh
            self.fuelPercent = fuelNow
            self.nearVehicleName = near
        }
    }

    // MARK: Driving physics (arcade-simulation feel)

    func isOnAsphalt(_ pos: SCNVector3) -> Bool {
        if abs(pos.x) < 4.6 { return true }
        if abs(pos.z - 70) < 4.1 { return true }
        // Diagonal oasis track approximated by distance to its line segment.
        let a = SCNVector3(-40, 0, 70)
        let b = SCNVector3(-92, 0, -52)
        let abx = b.x - a.x
        let abz = b.z - a.z
        let t = min(max(((pos.x - a.x) * abx + (pos.z - a.z) * abz) / (abx * abx + abz * abz), 0), 1)
        let closest = SCNVector3(a.x + abx * t, 0, a.z + abz * t)
        return pos.distanceXZ(to: closest) < 3.4
    }

    func updateDriving(dt: Float) {
        guard let car = activeVehicle else { return }
        let pos = car.node.position
        let onRoad = isOnAsphalt(pos)
        let inDunes = pos.x > 55 && pos.z < 45 && !onRoad

        // Inputs: hold-buttons, with the joystick as a fallback.
        var throttle: Float = gasPressed ? 1 : 0
        var brake: Float = brakePressed ? 1 : 0
        var steerInput: Float = 0
        if steerLeftPressed { steerInput += 1 }
        if steerRightPressed { steerInput -= 1 }
        if throttle == 0 && brake == 0 && abs(Float(moveVector.y)) > 0.15 {
            if moveVector.y < 0 { throttle = Float(-moveVector.y) } else { brake = Float(moveVector.y) }
        }
        if steerInput == 0 && abs(Float(moveVector.x)) > 0.15 {
            steerInput = Float(-moveVector.x)
        }

        // Speed-sensitive steering: sharp when slow, calm when fast.
        let speedAbs = abs(car.speed)
        let maxSteer: Float = 0.62 / (1 + speedAbs * 0.055)
        let targetSteer = steerInput * maxSteer
        let steerRate: Float = steerInput == 0 ? 7.5 : 5.0
        car.steerAngle += (targetSteer - car.steerAngle) * min(1, dt * steerRate)

        // Engine / brake / drag, with a realistic-feeling power curve.
        let fuelFactor: Float = fuel > 0 ? 1 : 0.25
        if throttle > 0 {
            let powerCurve = max(0.18, 1 - max(car.speed, 0) / car.topSpeed)
            car.speed += car.enginePower * powerCurve * throttle * fuelFactor * dt
            fuel = max(0, fuel - dt * (0.55 + speedAbs * 0.02))
        }
        if brake > 0 {
            if car.speed > 0.6 {
                car.speed -= 26 * brake * dt
            } else {
                car.speed -= 9 * brake * fuelFactor * dt
            }
        }
        if handbrakePressed {
            car.speed -= car.speed * min(1, dt * 1.6)
        }
        // Rolling resistance + aero drag; sand and dunes slow the car more.
        var drag: Float = onRoad ? 0.22 : 0.85
        if inDunes { drag += 0.9 }
        car.speed -= car.speed * drag * dt * 0.35
        let speedSign: Float = car.speed > 0 ? 1 : -1
        let rollingRate: Float = onRoad ? 0.7 : 2.4
        car.speed -= speedSign * min(abs(car.speed), dt * rollingRate)
        car.speed = min(max(car.speed, -11), car.topSpeed)

        // Bicycle-model yaw with grip; handbrake / sand allow drift.
        let wheelbase: Float = 3.1
        var gripFactor: Float = onRoad ? 1.0 : 0.72
        if handbrakePressed { gripFactor = 1.35 }
        if abs(car.speed) > 0.4 {
            let yawRate = car.speed / wheelbase * tanf(car.steerAngle) * gripFactor
            car.heading += yawRate * dt
        }

        // Velocity with lateral grip: low grip = sliding/drifting.
        let forward = SCNVector3(sinf(car.heading), 0, cosf(car.heading))
        let right = SCNVector3(-cosf(car.heading), 0, sinf(car.heading))
        let forwardSpeed = car.velocity.x * forward.x + car.velocity.z * forward.z
        let lateralSpeed = car.velocity.x * right.x + car.velocity.z * right.z
        let lateralGrip: Float = handbrakePressed ? 1.1 : (onRoad ? car.grip : car.grip * 0.38)
        let newLateral = lateralSpeed * expf(-lateralGrip * dt)
        // Blend the scalar speed into forward velocity for throttle feel.
        let newForward = forwardSpeed + (car.speed - forwardSpeed) * min(1, dt * 7)
        car.velocity = SCNVector3(
            forward.x * newForward + right.x * newLateral, 0,
            forward.z * newForward + right.z * newLateral
        )

        var newPos = SCNVector3(pos.x + car.velocity.x * dt, 0, pos.z + car.velocity.z * dt)
        newPos.x = min(max(newPos.x, -worldHalf + 4), worldHalf - 4)
        newPos.z = min(max(newPos.z, -worldHalf + 4), worldHalf - 4)

        // Simple obstacle collision: push out and kill speed into the object.
        for obstacle in obstacles {
            let dx = newPos.x - obstacle.x
            let dz = newPos.z - obstacle.z
            let distSq = dx * dx + dz * dz
            let minDist = obstacle.radius + 1.7
            if distSq < minDist * minDist && distSq > 0.0001 {
                let dist = sqrtf(distSq)
                newPos.x = obstacle.x + dx / dist * minDist
                newPos.z = obstacle.z + dz / dist * minDist
                if abs(car.speed) > 6 {
                    cameraShake = 0.35
                    playSound(1053)
                }
                car.speed *= 0.35
                car.velocity = SCNVector3(car.velocity.x * 0.3, 0, car.velocity.z * 0.3)
            }
        }
        car.node.position = newPos
        car.node.rotation = SCNVector4(0, 1, 0, car.heading)
        playerNode.position = newPos

        // Body roll / pitch and off-road shake.
        let rollSpeedFactor: Float = min(speedAbs / 22, 1)
        let rollTarget: Float = -car.steerAngle * rollSpeedFactor * 0.16
        var pitchTarget: Float = 0
        if throttle > 0 { pitchTarget -= 0.025 }
        if brake > 0 && car.speed > 1 { pitchTarget += 0.04 }
        let bodyBlend: Float = min(1, dt * 5)
        let currentPitch: Float = car.body.eulerAngles.x
        let currentRoll: Float = car.body.eulerAngles.z
        let newPitch: Float = currentPitch + (pitchTarget - currentPitch) * bodyBlend
        let newRoll: Float = currentRoll + (rollTarget - currentRoll) * bodyBlend
        car.body.eulerAngles = SCNVector3(newPitch, 0, newRoll)
        let shakeFactor: Float = min(speedAbs / 14, 1)
        car.body.position.y = onRoad ? 0 : sinf(elapsed * 22) * 0.035 * shakeFactor
        if !onRoad && speedAbs > 16 {
            cameraShake = max(cameraShake, 0.05)
        }

        // Wheels spin and front wheels visibly steer.
        car.wheelSpin += car.speed * dt / 0.48
        for wheel in car.wheels {
            wheel.rotation = SCNVector4(1, 0, 0, car.wheelSpin)
        }
        for pivot in car.frontPivots {
            pivot.rotation = SCNVector4(0, 1, 0, car.steerAngle)
        }

        // Dust: more on sand, most while drifting.
        let drifting = abs(newLateral) > 3.2
        let dustRate: CGFloat = speedAbs < 2 ? 0 : (onRoad ? (drifting ? 30 : 4) : (drifting ? 85 : 45))
        vehicleDust[ObjectIdentifier(car)]?.birthRate = dustRate

        // Refuel at the village canopy.
        if newPos.distanceXZ(to: SCNVector3(13, 0, 66)) < 9 && fuel < 100 {
            fuel = min(100, fuel + dt * 22)
            if Int(fuel) % 25 == 0 {
                showMessage("تعبئة بنزين… \(Int(fuel))٪")
            }
        }

        publishDrivingHUD()
    }

    func updateTraffic(dt: Float) {
        for car in vehicles where car.isTraffic {
            var targetSpeed: Float = 13
            // Slow down if the player or their car is just ahead.
            let focus = activeVehicle?.node.position ?? playerNode.position
            let ahead = SCNVector3(car.node.position.x + sinf(car.heading) * 9, 0,
                                   car.node.position.z + cosf(car.heading) * 9)
            if ahead.distanceXZ(to: focus) < 7 {
                targetSpeed = 0
            }
            car.speed += (targetSpeed - car.speed) * min(1, dt * 1.6)
            var z = car.node.position.z + car.trafficDirection * car.speed * dt
            if z > 192 { z = -192 }
            if z < -192 { z = 192 }
            car.node.position = SCNVector3(car.trafficLane, 0, z)
            car.node.rotation = SCNVector4(0, 1, 0, car.heading)
            car.wheelSpin += car.speed * dt / 0.48
            for wheel in car.wheels {
                wheel.rotation = SCNVector4(1, 0, 0, car.wheelSpin)
            }
        }
    }

    // MARK: Weapons

    func cycleWeapon() {
        var next = weapon
        for _ in 0..<3 {
            next = WeaponKind(rawValue: (next.rawValue + 1) % 3) ?? .net
            if next == .sniper && !sniperUnlocked {
                continue
            }
            break
        }
        weapon = next
        updateWeaponVisibility()
        publishWeaponHUD()
        playSound(1104)
    }

    func updateWeaponVisibility() {
        netNode.isHidden = weapon != .net
        rifleNode.isHidden = weapon != .rifle
        sniperNode.isHidden = weapon != .sniper
    }

    func publishWeaponHUD() {
        let name = weapon.displayName
        let ammo: String
        switch weapon {
        case .net: ammo = ""
        case .rifle: ammo = "\(ammoRifle) / 30"
        case .sniper: ammo = "\(ammoSniper) / 5"
        }
        let unlocked = sniperUnlocked
        DispatchQueue.main.async {
            self.weaponName = name
            self.ammoText = ammo
            self.sniperUnlocked = unlocked
        }
    }

    func reloadWeapon() {
        guard weapon != .net, reloadTimer <= 0 else { return }
        reloadTimer = weapon == .sniper ? 1.8 : 1.2
        showMessage("إعادة تعبئة…")
        playSound(1104)
    }

    func finishReload() {
        if weapon == .rifle { ammoRifle = 30 }
        if weapon == .sniper { ammoSniper = 5 }
        publishWeaponHUD()
        playSound(1103)
    }

    func fireWeapon() {
        guard activeVehicle == nil, fireCooldown <= 0, reloadTimer <= 0 else { return }
        let isSniper = weapon == .sniper
        if isSniper {
            guard ammoSniper > 0 else { reloadWeapon(); return }
            ammoSniper -= 1
            fireCooldown = 1.1
        } else {
            guard ammoRifle > 0 else { reloadWeapon(); return }
            ammoRifle -= 1
            fireCooldown = 0.22
        }
        publishWeaponHUD()
        playSound(isSniper ? 1025 : 1105)
        cameraShake = isSniper ? 0.22 : 0.1
        DispatchQueue.main.async {
            UIImpactFeedbackGenerator(style: isSniper ? .heavy : .medium).impactOccurred()
        }

        let origin = SCNVector3(playerNode.position.x, 1.7, playerNode.position.z)
        let range: Float = isSniper ? 95 : 48
        let facing = SCNVector3(sinf(playerHeading), 0, cosf(playerHeading))

        // Nearest dhab or wanted target inside a narrow aim cone.
        var bestDhab: Dhab?
        var bestTarget: WantedTarget?
        var bestDistance = range
        for dhab in dhabs {
            let offset = SCNVector3(dhab.node.position.x - origin.x, 0,
                                    dhab.node.position.z - origin.z)
            let distance = offset.lengthXZ
            if distance > range || distance < 1 { continue }
            let dir = offset.normalizedXZ
            if dir.x * facing.x + dir.z * facing.z < 0.965 { continue }
            if distance < bestDistance {
                bestDistance = distance
                bestDhab = dhab
                bestTarget = nil
            }
        }
        for target in wantedTargets where !target.isDown {
            let offset = SCNVector3(target.node.position.x - origin.x, 0,
                                    target.node.position.z - origin.z)
            let distance = offset.lengthXZ
            if distance > range || distance < 1 { continue }
            let dir = offset.normalizedXZ
            if dir.x * facing.x + dir.z * facing.z < 0.965 { continue }
            if distance < bestDistance {
                bestDistance = distance
                bestTarget = target
                bestDhab = nil
            }
        }

        let end: SCNVector3
        if let dhab = bestDhab {
            end = SCNVector3(dhab.node.position.x, 0.7, dhab.node.position.z)
            shootDhab(dhab)
        } else if let target = bestTarget {
            end = SCNVector3(target.node.position.x, 1.5, target.node.position.z)
            shootWantedTarget(target, damage: isSniper ? 2 : 1)
        } else {
            end = SCNVector3(origin.x + facing.x * range, 1.2, origin.z + facing.z * range)
            showMessage("أخطأت الهدف")
        }
        spawnTracer(from: origin, to: end)

        // Firing inside the village attracts police attention.
        if playerNode.position.distanceXZ(to: SCNVector3(0, 0, 70)) < 42 {
            addWanted(1)
        }
    }

    func shootDhab(_ dhab: Dhab) {
        let position = dhab.node.position
        dhab.node.removeFromParentNode()
        if let index = dhabs.firstIndex(where: { $0 === dhab }) {
            dhabs.remove(at: index)
        }
        scoreValue += dhab.value
        coinsValue += dhab.value / 2
        caughtValue += 1
        spawnFloatingText("+\(dhab.value)", at: position, golden: dhab.isGolden)
        showMessage(dhab.isGolden ? "ضب ذهبي! +\(dhab.value)" : "أصبت ضباً +\(dhab.value)")
        let newLevel = 1 + caughtValue / 5
        if newLevel > levelValue { levelValue = newLevel }
        missionDhabCaught()
        publishHUD()
        publishMap()
    }

    func shootWantedTarget(_ target: WantedTarget, damage: Int) {
        target.health -= damage
        addWanted(1)
        if target.health <= 0 {
            target.isDown = true
            target.node.rotation = SCNVector4(1, 0, 0, Float.pi / 2.2)
            target.node.position.y = 0.35
            showMessage("تم تحييد \(target.name)")
            missionWantedDown(target)
        } else {
            showMessage("أصبت \(target.name)")
        }
        publishHUD()
    }

    func spawnTracer(from start: SCNVector3, to end: SCNVector3) {
        let length = start.distanceXZ(to: end)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor(red: 1.0, green: 0.85, blue: 0.3, alpha: 0.9)
        let node = SCNNode(geometry: SCNCylinder(radius: 0.025, height: CGFloat(length)))
        node.geometry?.materials = [material]
        node.position = SCNVector3((start.x + end.x) / 2, (start.y + end.y) / 2, (start.z + end.z) / 2)
        node.look(at: end, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 1, 0))
        node.castsShadow = false
        scene.rootNode.addChildNode(node)
        tracers.append((node: node, age: 0))
    }

    func updateTracers(dt: Float) {
        var finished: [Int] = []
        for index in tracers.indices {
            tracers[index].age += dt
            tracers[index].node.opacity = CGFloat(max(0, 1 - tracers[index].age / 0.14))
            if tracers[index].age > 0.14 {
                finished.append(index)
            }
        }
        for index in finished.reversed() {
            tracers[index].node.removeFromParentNode()
            tracers.remove(at: index)
        }
    }

    // MARK: Missions

    func setupMission() {
        missionCount = 0
        missionTarget = nil
        missionWanted = nil
        let title: String
        let progress: String
        switch missionIndex % 6 {
        case 0:
            title = "مهمة: اصطد 3 ضبان"
            progress = "0 / 3"
        case 1:
            title = "مهمة توصيل: اذهب إلى الواحة"
            progress = "اتبع العلامة الصفراء"
            missionTarget = SCNVector3(-82, 0, -58)
        case 2:
            let target = wantedTargets.first(where: { !$0.isDown }) ?? wantedTargets.first
            missionWanted = target
            title = "مهمة مطلوب: حيّد \(target?.name ?? "المطلوب")"
            progress = "اتبع العلامة الصفراء"
            missionTarget = target?.node.position
        case 3:
            title = "مهمة: اصطد 5 ضبان"
            progress = "0 / 5"
        case 4:
            title = "مهمة توصيل: اذهب إلى الجبال الشمالية"
            progress = "اتبع العلامة الصفراء"
            missionTarget = SCNVector3(0, 0, -128)
        default:
            let target = wantedTargets.last(where: { !$0.isDown }) ?? wantedTargets.last
            missionWanted = target
            title = "مهمة مطلوب: حيّد \(target?.name ?? "المطلوب")"
            progress = "اتبع العلامة الصفراء"
            missionTarget = target?.node.position
        }
        if let target = missionTarget {
            missionBeacon.position = SCNVector3(target.x, 13, target.z)
            missionBeacon.isHidden = false
        } else {
            missionBeacon.isHidden = true
        }
        DispatchQueue.main.async {
            self.missionTitle = title
            self.missionProgress = progress
        }
    }

    func completeMission(reward: Int) {
        scoreValue += reward
        coinsValue += reward
        showMessage("أنجزت المهمة! +\(reward) عملة")
        playSound(1025)
        if missionIndex == 1 && !sniperUnlocked {
            DispatchQueue.main.async { self.sniperUnlocked = true }
            showMessage("فتحت القناصة!")
        }
        // Revive wanted targets for later missions.
        for target in wantedTargets where target.isDown {
            target.isDown = false
            target.health = 2
            target.node.rotation = SCNVector4(0, 1, 0, 0)
            target.node.position.y = 0
        }
        missionIndex += 1
        setupMission()
        publishHUD()
        publishWeaponHUD()
    }

    func missionDhabCaught() {
        let needed = missionIndex % 6 == 0 ? 3 : (missionIndex % 6 == 3 ? 5 : 0)
        guard needed > 0 else { return }
        missionCount += 1
        if missionCount >= needed {
            completeMission(reward: needed * 40)
        } else {
            let text = "\(missionCount) / \(needed)"
            DispatchQueue.main.async {
                self.missionProgress = text
            }
        }
    }

    func missionWantedDown(_ target: WantedTarget) {
        if missionWanted === target {
            completeMission(reward: 220)
        }
    }

    func checkMissionArrival() {
        // Keep the beacon on a moving wanted target.
        if let wanted = missionWanted, !wanted.isDown {
            missionTarget = wanted.node.position
            missionBeacon.position = SCNVector3(wanted.node.position.x, 13, wanted.node.position.z)
        }
        guard missionIndex % 6 == 1 || missionIndex % 6 == 4,
              let target = missionTarget else { return }
        let focus = activeVehicle?.node.position ?? playerNode.position
        if focus.distanceXZ(to: target) < 9 {
            completeMission(reward: 160)
        }
    }

    func updateWantedTargets(dt: Float) {
        for target in wantedTargets where !target.isDown {
            let position = target.node.position
            let distanceToPlayer = position.distanceXZ(to: playerNode.position)
            var speed: Float = 1.6
            var destination = target.target
            if distanceToPlayer < 16 && phaseInternal == .playing {
                // Flee away from the player.
                let away = SCNVector3(position.x - playerNode.position.x, 0,
                                      position.z - playerNode.position.z).normalizedXZ
                destination = SCNVector3(position.x + away.x * 22, 0, position.z + away.z * 22)
                speed = 5.6
            }
            let toDest = SCNVector3(destination.x - position.x, 0, destination.z - position.z)
            if toDest.lengthXZ < 0.8 {
                target.wanderTimer -= dt
                if target.wanderTimer <= 0 {
                    target.target = randomWanderTarget(near: position)
                    target.wanderTimer = Float.random(in: 2...5)
                }
                continue
            }
            let direction = toDest.normalizedXZ
            var newPos = SCNVector3(position.x + direction.x * speed * dt, 0,
                                    position.z + direction.z * speed * dt)
            newPos.x = min(max(newPos.x, -worldHalf + 6), worldHalf - 6)
            newPos.z = min(max(newPos.z, -worldHalf + 6), worldHalf - 6)
            target.node.position = newPos
            target.node.rotation = SCNVector4(0, 1, 0, atan2f(direction.x, direction.z))
            target.animPhase += dt * (speed > 3 ? 11 : 6)
            target.node.position.y = abs(sinf(target.animPhase)) * 0.07
        }
    }

    // MARK: Police / wanted level

    func addWanted(_ amount: Int) {
        wantedLevel = min(3, wantedLevel + amount)
        wantedDecayTimer = 45
        let stars = wantedLevel
        DispatchQueue.main.async {
            self.wantedStars = stars
        }
    }

    func updateWantedDecay(dt: Float) {
        guard wantedLevel > 0 else { return }
        wantedDecayTimer -= dt
        if wantedDecayTimer <= 0 {
            wantedLevel -= 1
            wantedDecayTimer = 45
            let stars = wantedLevel
            DispatchQueue.main.async {
                self.wantedStars = stars
            }
            if wantedLevel == 0 {
                showMessage("هدأت المطاردة")
            }
        }
    }

    func updatePolice(dt: Float) {
        guard let police = policeVehicle else { return }
        // Flashing light bar.
        let flash = sinf(elapsed * 9) > 0
        policeLightRed?.isHidden = wantedLevel == 0 ? false : flash
        policeLightBlue?.isHidden = wantedLevel == 0 ? false : !flash

        if policeCooldown > 0 {
            policeCooldown -= dt
        }
        guard wantedLevel > 0, phaseInternal == .playing, policeCooldown <= 0 else {
            police.speed = max(0, police.speed - dt * 8)
            return
        }
        let focus = activeVehicle?.node.position ?? playerNode.position
        let toPlayer = SCNVector3(focus.x - police.node.position.x, 0,
                                  focus.z - police.node.position.z)
        let distance = toPlayer.lengthXZ
        let desiredHeading = atan2f(toPlayer.x, toPlayer.z)
        police.heading = lerpAngle(from: police.heading, to: desiredHeading,
                                   factor: min(1, dt * 2.4))
        let topSpeed: Float = 15 + Float(wantedLevel) * 4.5
        police.speed += (min(topSpeed, distance * 0.9) - police.speed) * min(1, dt * 1.4)
        var newPos = SCNVector3(police.node.position.x + sinf(police.heading) * police.speed * dt, 0,
                                police.node.position.z + cosf(police.heading) * police.speed * dt)
        newPos.x = min(max(newPos.x, -worldHalf + 4), worldHalf - 4)
        newPos.z = min(max(newPos.z, -worldHalf + 4), worldHalf - 4)
        police.node.position = newPos
        police.node.rotation = SCNVector4(0, 1, 0, police.heading)
        police.wheelSpin += police.speed * dt / 0.48
        for wheel in police.wheels {
            wheel.rotation = SCNVector4(1, 0, 0, police.wheelSpin)
        }

        if distance < 4.2 {
            // Caught: fine, wanted cleared, brief cooldown.
            let fine = min(coinsValue, 60 * wantedLevel)
            coinsValue -= fine
            wantedLevel = 0
            policeCooldown = 20
            police.speed = 0
            if let car = activeVehicle {
                car.speed = 0
                car.velocity = SCNVector3(0, 0, 0)
            }
            showMessage("أمسكتك الدورية! غرامة \(fine)")
            playSound(1053)
            DispatchQueue.main.async {
                self.wantedStars = 0
            }
            publishHUD()
        }
    }

    // MARK: Day / night (gentle cycle)

    func updateDayNight(dt: Float) {
        dayTime += dt / 300
        if dayTime > 1 { dayTime -= 1 }
        // 0.32 = morning. Sun elevation follows a sine over the cycle.
        let sunAngle = (dayTime - 0.25) * Float.pi * 2
        let elevation = sinf(sunAngle)
        let daylight = min(max(elevation * 1.6 + 0.35, 0.12), 1)
        sunNode.light?.intensity = CGFloat(250 + daylight * 1000)
        sunNode.light?.color = elevation < 0.25
            ? UIColor(red: 1.0, green: 0.72, blue: 0.5, alpha: 1)
            : UIColor(red: 1.0, green: 0.94, blue: 0.84, alpha: 1)
        ambientNode.light?.intensity = CGFloat(140 + daylight * 330)
        scene.fogColor = UIColor(red: CGFloat(0.35 + daylight * 0.59),
                                 green: CGFloat(0.38 + daylight * 0.48),
                                 blue: CGFloat(0.5 + daylight * 0.2), alpha: 1)
    }
}
