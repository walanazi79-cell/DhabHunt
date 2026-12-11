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

        updatePlayerMovement(dt: dt)
        updateDhabs(dt: dt, passive: false)
        updateZone()

        if pendingCatch {
            pendingCatch = false
            processCatch()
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
            let current = dhab.node.rotation.w * (dhab.node.rotation.y < 0 ? -1 : 1)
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
        let distance: Float = 12.5
        let horizontal = cosf(pitch) * distance
        let height = sinf(pitch) * distance + 1.2
        let forward = SCNVector3(sinf(cameraYaw), 0, cosf(cameraYaw))
        let desired = SCNVector3(
            playerNode.position.x - forward.x * horizontal,
            height,
            playerNode.position.z - forward.z * horizontal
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
            at: SCNVector3(playerNode.position.x, 2.0, playerNode.position.z),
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
        DispatchQueue.main.async {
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
