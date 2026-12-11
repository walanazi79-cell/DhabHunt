import SceneKit
import UIKit

extension GameController {

    // MARK: - Scene setup

    func buildScene() {
        scene.background.contents = makeSkyImage()
        scene.fogColor = UIColor(red: 0.96, green: 0.85, blue: 0.65, alpha: 1)
        scene.fogStartDistance = 55
        scene.fogEndDistance = 130

        buildLights()
        buildCamera()
        buildGround()
        buildDecorations()
        buildBurrows()
        buildPlayer()
    }

    private func makeSkyImage() -> UIImage {
        let size = CGSize(width: 16, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [
                UIColor(red: 0.35, green: 0.65, blue: 0.9, alpha: 1).cgColor,
                UIColor(red: 0.65, green: 0.82, blue: 0.95, alpha: 1).cgColor,
                UIColor(red: 0.98, green: 0.87, blue: 0.66, alpha: 1).cgColor
            ] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors,
                                         locations: [0, 0.55, 1]) {
                context.cgContext.drawLinearGradient(
                    gradient,
                    start: CGPoint(x: 0, y: 0),
                    end: CGPoint(x: 0, y: size.height),
                    options: []
                )
            }
        }
    }

    private func makeSandTexture() -> UIImage {
        let size = CGSize(width: 256, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor(red: 0.93, green: 0.76, blue: 0.49, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for _ in 0..<2600 {
                let shade = CGFloat.random(in: 0.72...1.0)
                UIColor(red: 0.93 * shade, green: 0.74 * shade, blue: 0.46 * shade, alpha: 0.55).setFill()
                let dot = CGFloat.random(in: 1...2.6)
                context.fill(CGRect(x: CGFloat.random(in: 0...size.width),
                                    y: CGFloat.random(in: 0...size.height),
                                    width: dot, height: dot))
            }
        }
    }

    private func buildLights() {
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1150
        sun.light?.color = UIColor(red: 1.0, green: 0.94, blue: 0.84, alpha: 1)
        sun.light?.castsShadow = true
        sun.light?.shadowMode = .deferred
        sun.light?.shadowRadius = 4
        sun.light?.shadowColor = UIColor.black.withAlphaComponent(0.32)
        sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.light?.orthographicScale = 55
        sun.position = SCNVector3(35, 48, 22)
        sun.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(sun)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        ambient.light?.color = UIColor(red: 0.75, green: 0.85, blue: 1.0, alpha: 1)
        scene.rootNode.addChildNode(ambient)
    }

    private func buildCamera() {
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.1
        cameraNode.camera?.zFar = 220
        cameraNode.camera?.fieldOfView = 58
        cameraNode.position = SCNVector3(0, 7, -11)
        scene.rootNode.addChildNode(cameraNode)
    }

    private func buildGround() {
        let plane = SCNPlane(width: 150, height: 150)
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = makeSandTexture()
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.diffuse.contentsTransform = SCNMatrix4MakeScale(18, 18, 1)
        material.roughness.contents = 1.0
        plane.materials = [material]

        let ground = SCNNode(geometry: plane)
        ground.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
        ground.castsShadow = false
        scene.rootNode.addChildNode(ground)

        // Soft play-area boundary ring of stones.
        for i in 0..<48 {
            let angle = Float(i) / 48 * Float.pi * 2
            let stone = makeNode(
                geometry: SCNSphere(radius: 0.45),
                material: Palette.rockDark,
                position: SCNVector3(sinf(angle) * worldRadius, 0.18, cosf(angle) * worldRadius)
            )
            stone.scale = SCNVector3(1, 0.55, 1)
            scene.rootNode.addChildNode(stone)
        }
    }

    private func randomGroundPosition(minRadius: Float, maxRadius: Float) -> SCNVector3 {
        let angle = Float.random(in: 0...(Float.pi * 2))
        let radius = Float.random(in: minRadius...maxRadius)
        return SCNVector3(sinf(angle) * radius, 0, cosf(angle) * radius)
    }

    private func buildDecorations() {
        // Dunes: flattened spheres half-buried in the sand.
        for _ in 0..<14 {
            let pos = randomGroundPosition(minRadius: 18, maxRadius: 62)
            let dune = makeNode(geometry: SCNSphere(radius: 1), material: Palette.sandDark, position: pos)
            dune.scale = SCNVector3(Float.random(in: 6...13), Float.random(in: 0.8...1.8), Float.random(in: 4...8))
            dune.position.y = -0.35
            dune.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            scene.rootNode.addChildNode(dune)
        }

        // Rocks.
        for _ in 0..<26 {
            let pos = randomGroundPosition(minRadius: 7, maxRadius: 50)
            let rock = makeNode(
                geometry: SCNSphere(radius: CGFloat(Float.random(in: 0.35...1.1))),
                material: Bool.random() ? Palette.rock : Palette.rockDark,
                position: SCNVector3(pos.x, 0.22, pos.z)
            )
            rock.scale = SCNVector3(1, Float.random(in: 0.5...0.8), Float.random(in: 0.7...1.1))
            rock.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            scene.rootNode.addChildNode(rock)
        }

        // Dry bushes: a few tilted branches with sparse foliage blobs.
        for _ in 0..<22 {
            let bush = SCNNode()
            bush.position = randomGroundPosition(minRadius: 6, maxRadius: 50)
            for _ in 0..<5 {
                let branch = makeNode(
                    geometry: SCNCylinder(radius: 0.035, height: 0.9),
                    material: Palette.trunk,
                    position: SCNVector3(Float.random(in: -0.2...0.2), 0.4, Float.random(in: -0.2...0.2))
                )
                branch.rotation = SCNVector4(Float.random(in: -0.5...0.5), 0, Float.random(in: -0.5...0.5), 1)
                bush.addChildNode(branch)
            }
            for _ in 0..<4 {
                let blob = makeNode(
                    geometry: SCNSphere(radius: CGFloat(Float.random(in: 0.22...0.4))),
                    material: Palette.bush,
                    position: SCNVector3(Float.random(in: -0.45...0.45),
                                         Float.random(in: 0.55...0.95),
                                         Float.random(in: -0.45...0.45))
                )
                blob.scale = SCNVector3(1, 0.65, 1)
                bush.addChildNode(blob)
            }
            scene.rootNode.addChildNode(bush)
        }

        // A few ghaf-style trees for landmarks.
        let treeSpots: [SCNVector3] = [
            SCNVector3(-20, 0, 14), SCNVector3(24, 0, -10),
            SCNVector3(-14, 0, -26), SCNVector3(30, 0, 22),
            SCNVector3(6, 0, 34)
        ]
        for spot in treeSpots {
            scene.rootNode.addChildNode(makeTree(at: spot))
        }
    }

    private func makeTree(at position: SCNVector3) -> SCNNode {
        let tree = SCNNode()
        tree.position = position

        let trunk = makeNode(geometry: SCNCylinder(radius: 0.28, height: 3.4),
                             material: Palette.trunk,
                             position: SCNVector3(0, 1.7, 0))
        trunk.rotation = SCNVector4(0, 0, 1, 0.12)
        tree.addChildNode(trunk)

        for i in 0..<4 {
            let angle = Float(i) * Float.pi / 2
            let canopy = makeNode(
                geometry: SCNSphere(radius: 1.7),
                material: Palette.canopy,
                position: SCNVector3(sinf(angle) * 1.1, 3.9 + Float(i % 2) * 0.35, cosf(angle) * 1.1)
            )
            canopy.scale = SCNVector3(1.25, 0.42, 1.25)
            tree.addChildNode(canopy)
        }
        return tree
    }

    private func buildBurrows() {
        let spots: [SCNVector3] = [
            SCNVector3(-12, 0, 10), SCNVector3(14, 0, 16), SCNVector3(20, 0, -18),
            SCNVector3(-22, 0, -12), SCNVector3(4, 0, -30), SCNVector3(-32, 0, 20),
            SCNVector3(34, 0, 6), SCNVector3(-6, 0, 36)
        ]
        burrowPositions = spots

        for spot in spots {
            let burrow = SCNNode()
            burrow.position = spot

            // Sand mound behind the hole.
            let mound = makeNode(geometry: SCNSphere(radius: 1.5),
                                 material: Palette.sandDark,
                                 position: SCNVector3(0, -0.55, -0.9))
            mound.scale = SCNVector3(1.2, 0.55, 1)
            burrow.addChildNode(mound)

            // Dark hole.
            let hole = makeNode(geometry: SCNCylinder(radius: 0.85, height: 0.02),
                                material: Palette.burrowDark,
                                position: SCNVector3(0, 0.03, 0.25))
            hole.castsShadow = false
            burrow.addChildNode(hole)

            // Raised rim.
            let rim = makeNode(geometry: SCNTorus(ringRadius: 0.85, pipeRadius: 0.16),
                               material: Palette.sandDark,
                               position: SCNVector3(0, 0.05, 0.25))
            rim.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
            rim.scale = SCNVector3(1, 1, 0.55)
            burrow.addChildNode(rim)

            burrow.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...(Float.pi * 2)))
            scene.rootNode.addChildNode(burrow)
        }
    }

    // MARK: - Player

    private func buildPlayer() {
        let player = SCNNode()
        player.position = SCNVector3(0, 0, 0)

        // Legs (pivot at hip so they can swing).
        func makeLeg(x: Float) -> SCNNode {
            let hip = SCNNode()
            hip.position = SCNVector3(x, 0.95, 0)
            let leg = makeNode(geometry: SCNCapsule(capRadius: 0.16, height: 0.95),
                               material: Palette.pants,
                               position: SCNVector3(0, -0.45, 0))
            hip.addChildNode(leg)
            let boot = makeNode(geometry: SCNBox(width: 0.26, height: 0.16, length: 0.44, chamferRadius: 0.05),
                                material: Palette.trunk,
                                position: SCNVector3(0, -0.88, 0.08))
            hip.addChildNode(boot)
            return hip
        }
        leftLeg = makeLeg(x: -0.22)
        rightLeg = makeLeg(x: 0.22)
        player.addChildNode(leftLeg)
        player.addChildNode(rightLeg)

        // Torso.
        let torso = makeNode(geometry: SCNCapsule(capRadius: 0.42, height: 1.15),
                             material: Palette.shirt,
                             position: SCNVector3(0, 1.55, 0))
        torso.scale = SCNVector3(1, 1, 0.78)
        player.addChildNode(torso)

        // Belt.
        let belt = makeNode(geometry: SCNCylinder(radius: 0.44, height: 0.18),
                            material: Palette.trunk,
                            position: SCNVector3(0, 1.08, 0))
        belt.scale = SCNVector3(1, 1, 0.78)
        player.addChildNode(belt)

        // Arms (pivot at shoulder).
        func makeArm(x: Float) -> SCNNode {
            let shoulder = SCNNode()
            shoulder.position = SCNVector3(x, 1.95, 0)
            let arm = makeNode(geometry: SCNCapsule(capRadius: 0.14, height: 0.85),
                               material: Palette.shirt,
                               position: SCNVector3(0, -0.38, 0))
            shoulder.addChildNode(arm)
            let hand = makeNode(geometry: SCNSphere(radius: 0.15),
                                material: Palette.skin,
                                position: SCNVector3(0, -0.82, 0))
            shoulder.addChildNode(hand)
            return shoulder
        }
        leftArm = makeArm(x: -0.55)
        rightArm = makeArm(x: 0.55)
        player.addChildNode(leftArm)
        player.addChildNode(rightArm)

        // Head + hat.
        let head = makeNode(geometry: SCNSphere(radius: 0.36),
                            material: Palette.skin,
                            position: SCNVector3(0, 2.45, 0))
        player.addChildNode(head)

        let brim = makeNode(geometry: SCNCylinder(radius: 0.58, height: 0.07),
                            material: Palette.hat,
                            position: SCNVector3(0, 2.68, 0))
        player.addChildNode(brim)
        let crown = makeNode(geometry: SCNCylinder(radius: 0.34, height: 0.34),
                             material: Palette.hat,
                             position: SCNVector3(0, 2.86, 0))
        player.addChildNode(crown)

        // Eyes.
        for x in [Float(-0.13), Float(0.13)] {
            let eye = makeNode(geometry: SCNSphere(radius: 0.045),
                               material: Palette.black,
                               position: SCNVector3(x, 2.5, 0.33))
            player.addChildNode(eye)
        }

        // Net held in the right hand, pointing forward (+Z).
        let net = SCNNode()
        net.position = SCNVector3(0.55, 1.25, 0.25)
        let handle = makeNode(geometry: SCNCylinder(radius: 0.045, height: 1.7),
                              material: Palette.wood,
                              position: SCNVector3(0, 0, 0.75))
        handle.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        net.addChildNode(handle)

        let ring = makeNode(geometry: SCNTorus(ringRadius: 0.62, pipeRadius: 0.045),
                            material: Palette.netRing,
                            position: SCNVector3(0, 0.05, 1.65))
        net.addChildNode(ring)

        let meshMaterial = SCNMaterial()
        meshMaterial.lightingModel = .constant
        meshMaterial.diffuse.contents = UIColor.white.withAlphaComponent(0.28)
        meshMaterial.isDoubleSided = true
        let mesh = SCNNode(geometry: SCNCylinder(radius: 0.6, height: 0.01))
        mesh.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        mesh.geometry?.materials = [meshMaterial]
        mesh.position = SCNVector3(0, 0.05, 1.66)
        mesh.castsShadow = false
        net.addChildNode(mesh)

        netNode = net
        player.addChildNode(net)

        playerNode = player
        scene.rootNode.addChildNode(player)
    }

    // MARK: - Dhab model

    func makeDhabNode(golden: Bool) -> (node: SCNNode, legs: [SCNNode], tail: SCNNode) {
        let bodyMaterial = golden ? Palette.golden : Palette.dhabBody
        let darkMaterial = golden ? Palette.golden : Palette.dhabDark

        let root = SCNNode()

        // Flattened body.
        let body = makeNode(geometry: SCNSphere(radius: 0.55),
                            material: bodyMaterial,
                            position: SCNVector3(0, 0.34, 0))
        body.scale = SCNVector3(0.95, 0.48, 1.45)
        root.addChildNode(body)

        // Belly plate.
        let belly = makeNode(geometry: SCNSphere(radius: 0.5),
                             material: golden ? Palette.golden : Palette.dhabBelly,
                             position: SCNVector3(0, 0.24, 0.05))
        belly.scale = SCNVector3(0.8, 0.35, 1.25)
        root.addChildNode(belly)

        // Head + snout.
        let head = makeNode(geometry: SCNSphere(radius: 0.34),
                            material: bodyMaterial,
                            position: SCNVector3(0, 0.42, 0.85))
        head.scale = SCNVector3(0.95, 0.75, 1)
        root.addChildNode(head)

        let snout = makeNode(geometry: SCNBox(width: 0.42, height: 0.24, length: 0.4, chamferRadius: 0.09),
                             material: darkMaterial,
                             position: SCNVector3(0, 0.36, 1.18))
        root.addChildNode(snout)

        for x in [Float(-0.2), Float(0.2)] {
            let eye = makeNode(geometry: SCNSphere(radius: 0.07),
                               material: Palette.black,
                               position: SCNVector3(x, 0.56, 1.02))
            root.addChildNode(eye)
        }

        // Back spikes.
        for i in 0..<6 {
            let z = Float(0.55) - Float(i) * 0.24
            let spike = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.09, height: 0.24),
                                 material: darkMaterial,
                                 position: SCNVector3(0, 0.62, z))
            root.addChildNode(spike)
        }

        // Spiky tail: shrinking cones trailing behind (-Z), grouped for wagging.
        let tail = SCNNode()
        tail.position = SCNVector3(0, 0.34, -0.75)
        for i in 0..<5 {
            let segment = makeNode(
                geometry: SCNCone(topRadius: 0.02,
                                  bottomRadius: CGFloat(0.26 - Float(i) * 0.04),
                                  height: 0.42),
                material: darkMaterial,
                position: SCNVector3(0, 0, -Float(i) * 0.34 - 0.15)
            )
            segment.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
            segment.scale = SCNVector3(1.15, 1, 0.55)
            tail.addChildNode(segment)

            let tailSpike = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.07, height: 0.2),
                                     material: darkMaterial,
                                     position: SCNVector3(0, 0.16, -Float(i) * 0.34 - 0.15))
            tail.addChildNode(tailSpike)
        }
        root.addChildNode(tail)

        // Legs with little feet.
        var legs: [SCNNode] = []
        let legSpots: [(Float, Float)] = [(-0.5, 0.55), (0.5, 0.55), (-0.52, -0.55), (0.52, -0.55)]
        for spot in legSpots {
            let legPivot = SCNNode()
            legPivot.position = SCNVector3(spot.0, 0.3, spot.1)
            let leg = makeNode(geometry: SCNCapsule(capRadius: 0.11, height: 0.42),
                               material: darkMaterial,
                               position: SCNVector3(0, -0.14, 0))
            legPivot.addChildNode(leg)
            let foot = makeNode(geometry: SCNBox(width: 0.22, height: 0.09, length: 0.34, chamferRadius: 0.04),
                                material: darkMaterial,
                                position: SCNVector3(0, -0.3, 0.08))
            legPivot.addChildNode(foot)
            root.addChildNode(legPivot)
            legs.append(legPivot)
        }

        return (root, legs, tail)
    }
}
