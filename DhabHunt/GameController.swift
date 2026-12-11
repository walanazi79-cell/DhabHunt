import AudioToolbox
import Combine
import Foundation
import SceneKit
import UIKit

/// Owns the SceneKit scene, the game loop and all HUD state.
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
    @Published var timeLeft = 90
    @Published var level = 1
    @Published var combo = 0
    @Published var bestScore = 0
    @Published var catchMessage = ""
    @Published var catchMessageID = 0
    @Published var speedLevel = 0
    @Published var netLevel = 0
    @Published var timeLevel = 0

    // MARK: Scene graph

    let scene = SCNScene()
    var cameraNode = SCNNode()
    var playerNode = SCNNode()
    var netNode = SCNNode()
    var leftLeg = SCNNode()
    var rightLeg = SCNNode()
    var leftArm = SCNNode()
    var rightArm = SCNNode()
    var burrowPositions: [SCNVector3] = []

    let worldRadius: Float = 54

    // MARK: Internal game state (render thread unless noted)

    private var phaseInternal: GamePhase = .ready
    private var dhabs: [Dhab] = []
    private var lastTime: TimeInterval = 0
    private var timeRemaining: Float = 90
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
    private var playerHeading: Float = 0
    private var pendingCatch = false
    private var pendingReset = false

    /// Set from the joystick on the main thread; read in the update loop.
    var moveVector = CGPoint.zero
    /// Set from camera drag gestures on the main thread.
    var cameraYaw: Float = 0

    private let bestScoreKey = "dhabHuntBestScore"

    override init() {
        super.init()
        bestScore = UserDefaults.standard.integer(forKey: bestScoreKey)
        buildScene()
        resetWorld()
        updateCamera(dt: 0, snap: true)
    }

    // MARK: - Derived values

    private var playerSpeed: Float {
        return 6.2 + Float(speedLevel) * 0.8
    }

    private var netRange: Float {
        return 3.0 + Float(netLevel) * 0.55
    }

    private var desiredDhabCount: Int {
        return min(5 + levelValue, 9)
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

    func buyTimeUpgrade() {
        let cost = upgradeCost(forLevel: timeLevel)
        guard coinsValue >= cost else { return }
        coinsValue -= cost
        if phaseInternal == .playing || phaseInternal == .paused {
            timeRemaining += 10
        }
        DispatchQueue.main.async {
            self.coins = self.coinsValue
            self.timeLevel += 1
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

        scoreValue = 0
        caughtValue = 0
        levelValue = 1
        comboCount = 0
        comboTimer = 0
        catchCooldown = 0
        netAnimTimer = 0
        spawnTimer = 0
        timeRemaining = 90 + Float(timeLevel) * 10
        playerNode.position = SCNVector3(0, 0, 0)
        playerHeading = 0
        playerNode.rotation = SCNVector4(0, 1, 0, 0)
        cameraYaw = 0

        for _ in 0..<desiredDhabCount {
            spawnDhab()
        }
        publishHUD()
    }

    private func spawnDhab() {
        let golden = Float.random(in: 0...1) < 0.08
        let scale = golden ? Float.random(in: 0.85...1.05) : Float.random(in: 0.8...1.35)
        let parts = makeDhabNode(golden: golden)
        parts.node.scale = SCNVector3(scale, scale, scale)

        // Spawn away from the player, inside the world.
        var position = SCNVector3(18, 0, 18)
        for _ in 0..<12 {
            let angle = Float.random(in: 0...(Float.pi * 2))
            let radius = Float.random(in: 14...46)
            let candidate = SCNVector3(sinf(angle) * radius, 0, cosf(angle) * radius)
            if candidate.distanceXZ(to: playerNode.position) > 13 {
                position = candidate
                break
            }
        }
        parts.node.position = position

        let speedBoost = Float(levelValue - 1) * 0.35
        let dhab = Dhab(
            node: parts.node,
            legs: parts.legs,
            tail: parts.tail,
            wanderSpeed: Float.random(in: 1.1...1.9),
            fleeSpeed: Float.random(in: 5.0...6.6) + speedBoost + (golden ? 0.9 : 0),
            value: golden ? 250 : Int(55 - scale * 22) + Int.random(in: 0...12),
            isGolden: golden,
            target: randomWanderTarget(near: position)
        )
        dhab.wanderTimer = Float.random(in: 1...4)
        dhabs.append(dhab)
        scene.rootNode.addChildNode(parts.node)
    }

    private func randomWanderTarget(near position: SCNVector3) -> SCNVector3 {
        let angle = Float.random(in: 0...(Float.pi * 2))
        let radius = Float.random(in: 4...14)
        var target = SCNVector3(position.x + sinf(angle) * radius, 0, position.z + cosf(angle) * radius)
        let dist = target.lengthXZ
        if dist > worldRadius - 4 {
            let clamped = target.normalizedXZ
            target = SCNVector3(clamped.x * (worldRadius - 6), 0, clamped.z * (worldRadius - 6))
        }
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

        if pendingReset {
            pendingReset = false
            resetWorld()
        }

        if phaseInternal == .playing {
            updateGame(dt: dt)
        } else if phaseInternal == .ready || phaseInternal == .gameOver {
            // Gentle idle life behind the menus.
            updateDhabs(dt: dt, passive: true)
            animatePlayer(dt: dt, moving: false)
        }

        updateNetAnimation(dt: dt)
        updateCamera(dt: dt, snap: false)
    }

    private func updateGame(dt: Float) {
        timeRemaining -= dt
        if timeRemaining <= 0 {
            timeRemaining = 0
            finishRound()
            publishHUD()
            return
        }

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

        if pendingCatch {
            pendingCatch = false
            processCatch()
        }

        spawnTimer -= dt
        if dhabs.count < desiredDhabCount && spawnTimer <= 0 {
            spawnDhab()
            spawnTimer = 0.7
        }

        publishTimeIfNeeded()
    }

    private func finishRound() {
        setPhase(.gameOver)
        if scoreValue > bestScore {
            let newBest = scoreValue
            UserDefaults.standard.set(newBest, forKey: bestScoreKey)
            DispatchQueue.main.async {
                self.bestScore = newBest
            }
        }
        playSound(1025)
    }

    // MARK: Player movement & animation

    private func updatePlayerMovement(dt: Float) {
        let input = moveVector
        let forwardInput = Float(-input.y)
        let rightInput = Float(input.x)
        let magnitude = sqrtf(forwardInput * forwardInput + rightInput * rightInput)

        if magnitude < 0.12 {
            animatePlayer(dt: dt, moving: false)
            return
        }

        let forward = SCNVector3(sinf(cameraYaw), 0, cosf(cameraYaw))
        let right = SCNVector3(-cosf(cameraYaw), 0, sinf(cameraYaw))
        var direction = SCNVector3(
            forward.x * forwardInput + right.x * rightInput,
            0,
            forward.z * forwardInput + right.z * rightInput
        ).normalizedXZ

        let speed = playerSpeed * min(magnitude, 1)
        var newPosition = SCNVector3(
            playerNode.position.x + direction.x * speed * dt,
            0,
            playerNode.position.z + direction.z * speed * dt
        )
        let distFromCenter = newPosition.lengthXZ
        if distFromCenter > worldRadius - 2 {
            let clamped = newPosition.normalizedXZ
            newPosition = SCNVector3(clamped.x * (worldRadius - 2), 0, clamped.z * (worldRadius - 2))
        }
        playerNode.position = newPosition

        let targetHeading = atan2f(direction.x, direction.z)
        playerHeading = lerpAngle(from: playerHeading, to: targetHeading, factor: min(1, dt * 10))
        playerNode.rotation = SCNVector4(0, 1, 0, playerHeading)

        direction = SCNVector3(sinf(playerHeading), 0, cosf(playerHeading))
        _ = direction
        animatePlayer(dt: dt, moving: true)
    }

    private func animatePlayer(dt: Float, moving: Bool) {
        if moving {
            walkCycle += dt * 11
        } else {
            walkCycle += dt * 2
        }
        let swing: Float = moving ? 0.75 : 0.06
        let phase = sinf(walkCycle)
        leftLeg.rotation = SCNVector4(1, 0, 0, phase * swing)
        rightLeg.rotation = SCNVector4(1, 0, 0, -phase * swing)
        leftArm.rotation = SCNVector4(1, 0, 0, -phase * swing * 0.7)
        // Right arm holds the net forward; small counter-swing only.
        rightArm.rotation = SCNVector4(1, 0, 0, -0.85 + phase * swing * 0.25)
        playerNode.position.y = moving ? absf(cosf(walkCycle)) * 0.09 : sinf(walkCycle) * 0.02
    }

    private func updateNetAnimation(dt: Float) {
        if netAnimTimer > 0 {
            netAnimTimer -= dt
            let progress = 1 - max(netAnimTimer, 0) / 0.35
            let swing = sinf(progress * Float.pi)
            netNode.rotation = SCNVector4(1, 0, 0, -swing * 1.15)
            netNode.position.y = 1.25 - swing * 0.55
        } else {
            netNode.rotation = SCNVector4(1, 0, 0, 0)
            netNode.position.y = 1.25
        }
    }

    // MARK: Dhab behaviour

    private func updateDhabs(dt: Float, passive: Bool) {
        var escaped: [Dhab] = []

        for dhab in dhabs {
            let position = dhab.node.position
            let distanceToPlayer = position.distanceXZ(to: playerNode.position)

            if !passive && !dhab.isFleeing && distanceToPlayer < 8.5 {
                dhab.isFleeing = true
                dhab.target = nearestBurrow(to: position)
            }

            var speed = dhab.wanderSpeed
            if dhab.isFleeing && !passive {
                speed = dhab.fleeSpeed
                if distanceToPlayer > 16 {
                    dhab.isFleeing = false
                    dhab.target = randomWanderTarget(near: position)
                    dhab.wanderTimer = Float.random(in: 1...3)
                }
            }

            let toTarget = SCNVector3(dhab.target.x - position.x, 0, dhab.target.z - position.z)
            let distanceToTarget = toTarget.lengthXZ

            if dhab.isFleeing && !passive && distanceToTarget < 1.3 {
                escaped.append(dhab)
                continue
            }

            if distanceToTarget < 0.6 {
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
            animateDhab(dhab, dt: dt, speedFactor: dhab.isFleeing ? 2.2 : 1)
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
        dhab.animPhase += dt * 9 * speedFactor
        let wiggle = sinf(dhab.animPhase)
        for (index, leg) in dhab.legs.enumerated() {
            let sign: Float = index % 2 == 0 ? 1 : -1
            leg.rotation = SCNVector4(1, 0, 0, wiggle * sign * 0.55 * speedFactor)
        }
        dhab.tail.rotation = SCNVector4(0, 1, 0, sinf(dhab.animPhase * 0.7) * 0.28)
        dhab.node.position.y = absf(sinf(dhab.animPhase)) * 0.05 * speedFactor
    }

    // MARK: Catching

    private func processCatch() {
        guard catchCooldown <= 0 else { return }
        catchCooldown = 0.55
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
            if distance > 1.5 && dot < 0.15 {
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

        caughtDhab.node.removeFromParentNode()
        if let index = dhabs.firstIndex(where: { $0 === caughtDhab }) {
            dhabs.remove(at: index)
        }

        if comboTimer > 0 {
            comboCount += 1
        } else {
            comboCount = 1
        }
        comboTimer = 5
        let bonus = (comboCount - 1) * 10
        let earned = caughtDhab.value + bonus

        scoreValue += earned
        coinsValue += earned / 2
        caughtValue += 1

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
    }

    // MARK: Camera

    private func updateCamera(dt: Float, snap: Bool) {
        let forward = SCNVector3(sinf(cameraYaw), 0, cosf(cameraYaw))
        let desired = SCNVector3(
            playerNode.position.x - forward.x * 10.5,
            6.4,
            playerNode.position.z - forward.z * 10.5
        )
        if snap || dt <= 0 {
            cameraNode.position = desired
        } else {
            let factor = min(1, dt * 5)
            cameraNode.position = SCNVector3(
                cameraNode.position.x + (desired.x - cameraNode.position.x) * factor,
                cameraNode.position.y + (desired.y - cameraNode.position.y) * factor,
                cameraNode.position.z + (desired.z - cameraNode.position.z) * factor
            )
        }
        cameraNode.look(at: SCNVector3(playerNode.position.x, 1.6, playerNode.position.z))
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

    private var lastPublishedTime = -1

    private func publishTimeIfNeeded() {
        let seconds = Int(ceilf(timeRemaining))
        if seconds != lastPublishedTime {
            lastPublishedTime = seconds
            DispatchQueue.main.async {
                self.timeLeft = seconds
            }
        }
    }

    private func publishHUD() {
        let snapshotScore = scoreValue
        let snapshotCaught = caughtValue
        let snapshotCoins = coinsValue
        let snapshotLevel = levelValue
        let snapshotCombo = comboCount
        let snapshotTime = Int(ceilf(timeRemaining))
        lastPublishedTime = snapshotTime
        DispatchQueue.main.async {
            self.score = snapshotScore
            self.caught = snapshotCaught
            self.coins = snapshotCoins
            self.level = snapshotLevel
            self.combo = snapshotCombo
            self.timeLeft = snapshotTime
        }
    }

    private func playSound(_ soundID: SystemSoundID) {
        AudioServicesPlaySystemSound(soundID)
    }
}
