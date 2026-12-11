import SceneKit
import UIKit

extension GameController {

    // MARK: - Scene setup

    func buildScene() {
        scene.background.contents = makeSkyImage()
        scene.fogColor = UIColor(red: 0.94, green: 0.86, blue: 0.7, alpha: 1)
        scene.fogStartDistance = 90
        scene.fogEndDistance = 320

        buildLights()
        buildCamera()
        buildGround()
        buildRoads()
        buildVillage()
        buildOasis()
        buildMountains()
        buildDunes()
        buildScatter()
        buildBurrows()
        buildPlayer()
        buildWeapons()
        buildVehicles()
        buildWantedTargets()
        buildPolice()
        buildMissionBeacon()
        buildMarker()
    }

    private func makeSkyImage() -> UIImage {
        let size = CGSize(width: 16, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            let colors = [
                UIColor(red: 0.3, green: 0.62, blue: 0.92, alpha: 1).cgColor,
                UIColor(red: 0.62, green: 0.82, blue: 0.96, alpha: 1).cgColor,
                UIColor(red: 0.99, green: 0.89, blue: 0.7, alpha: 1).cgColor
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

    /// Very soft, large-scale sand variation. No speckles, no square dots:
    /// just gentle tonal clouds so the ground reads smooth from the camera.
    private func makeSandTexture() -> UIImage {
        let size = CGSize(width: 512, height: 512)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor(red: 0.94, green: 0.78, blue: 0.52, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for _ in 0..<90 {
                let lighter = Bool.random()
                let color = lighter
                    ? UIColor(red: 0.97, green: 0.84, blue: 0.6, alpha: 0.16)
                    : UIColor(red: 0.88, green: 0.69, blue: 0.43, alpha: 0.14)
                color.setFill()
                let w = CGFloat.random(in: 90...240)
                let h = w * CGFloat.random(in: 0.35...0.6)
                let rect = CGRect(x: CGFloat.random(in: -60...size.width),
                                  y: CGFloat.random(in: -40...size.height),
                                  width: w, height: h)
                context.cgContext.fillEllipse(in: rect)
            }
        }
    }

    private func buildLights() {
        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1200
        sun.light?.color = UIColor(red: 1.0, green: 0.94, blue: 0.84, alpha: 1)
        sun.light?.castsShadow = true
        sun.light?.shadowMode = .deferred
        sun.light?.shadowRadius = 4
        sun.light?.shadowColor = UIColor.black.withAlphaComponent(0.3)
        sun.light?.shadowMapSize = CGSize(width: 2048, height: 2048)
        sun.light?.orthographicScale = 48
        sun.position = SCNVector3(45, 70, 30)
        sun.look(at: SCNVector3(0, 0, 0), up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        scene.rootNode.addChildNode(sun)
        sunNode = sun

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 450
        ambient.light?.color = UIColor(red: 0.75, green: 0.85, blue: 1.0, alpha: 1)
        scene.rootNode.addChildNode(ambient)
        ambientNode = ambient

        // Visible sun disc far away in the sky.
        let discMaterial = SCNMaterial()
        discMaterial.lightingModel = .constant
        discMaterial.diffuse.contents = UIColor(red: 1.0, green: 0.95, blue: 0.8, alpha: 1)
        let disc = SCNNode(geometry: SCNSphere(radius: 9))
        disc.geometry?.materials = [discMaterial]
        disc.position = SCNVector3(190, 150, 120)
        disc.castsShadow = false
        scene.rootNode.addChildNode(disc)
    }

    private func buildCamera() {
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 0.1
        cameraNode.camera?.zFar = 700
        cameraNode.camera?.fieldOfView = 60
        cameraNode.position = SCNVector3(0, 8, 58)
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: - Ground and roads

    private func buildGround() {
        let plane = SCNPlane(width: 460, height: 460)
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = makeSandTexture()
        material.diffuse.wrapS = .repeat
        material.diffuse.wrapT = .repeat
        material.diffuse.contentsTransform = SCNMatrix4MakeScale(7, 7, 1)
        material.roughness.contents = 1.0
        plane.materials = [material]

        let ground = SCNNode(geometry: plane)
        ground.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
        ground.castsShadow = false
        scene.rootNode.addChildNode(ground)

        // Gentle tonal patches and gravel flats for variety at ground level.
        for _ in 0..<46 {
            let pos = randomWorldPosition(margin: 12)
            let patch = makeNode(geometry: SCNCylinder(radius: CGFloat(Float.random(in: 5...13)), height: 0.04),
                                 material: Bool.random() ? Palette.sandLight : Palette.gravel,
                                 position: SCNVector3(pos.x, 0.02, pos.z))
            patch.scale = SCNVector3(1, 1, Float.random(in: 0.55...0.9))
            patch.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            patch.castsShadow = false
            scene.rootNode.addChildNode(patch)
        }
    }

    /// Asphalt road running north-south through the village, plus a cross
    /// road to the oasis, with dashes, lamps and Arabic direction signs.
    private func buildRoads() {
        addRoad(from: SCNVector3(0, 0, -195), to: SCNVector3(0, 0, 195), width: 8)
        addRoad(from: SCNVector3(-150, 0, 70), to: SCNVector3(150, 0, 70), width: 7)
        // Diagonal track from the cross road toward the oasis.
        addRoad(from: SCNVector3(-40, 0, 70), to: SCNVector3(-92, 0, -52), width: 5.5)

        for z in stride(from: -180, through: 180, by: 36) {
            if abs(z - 70) < 10 { continue }
            addLamp(at: SCNVector3(5.4, 0, Float(z)))
            addLamp(at: SCNVector3(-5.4, 0, Float(z + 18)))
        }
        for x in stride(from: -135, through: 135, by: 45) {
            if abs(x) < 10 { continue }
            addLamp(at: SCNVector3(Float(x), 0, 75.2))
        }

        addSign(at: SCNVector3(6.5, 0, 58), yaw: Float.pi, text: "الواحة")
        addSign(at: SCNVector3(-6.5, 0, 82), yaw: 0, text: "القرية")
        addSign(at: SCNVector3(6.5, 0, -30), yaw: Float.pi, text: "الكثبان")
        addSign(at: SCNVector3(-6.5, 0, -95), yaw: 0, text: "الجبال")
        addSign(at: SCNVector3(-58, 0, 64), yaw: Float.pi / 2, text: "الواحة")
    }

    private func addRoad(from start: SCNVector3, to end: SCNVector3, width: Float) {
        let dx = end.x - start.x
        let dz = end.z - start.z
        let length = sqrtf(dx * dx + dz * dz)
        let yaw = atan2f(dx, dz)

        let road = makeNode(geometry: SCNPlane(width: CGFloat(width), height: CGFloat(length)),
                            material: Palette.asphalt,
                            position: SCNVector3((start.x + end.x) / 2, 0.05, (start.z + end.z) / 2))
        road.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
        // Rotate around world Y after laying flat.
        let roadHolder = SCNNode()
        roadHolder.position = road.position
        road.position = SCNVector3(0, 0, 0)
        roadHolder.rotation = SCNVector4(0, 1, 0, yaw)
        roadHolder.addChildNode(road)
        road.castsShadow = false
        scene.rootNode.addChildNode(roadHolder)

        // Centre dashes.
        let dashCount = Int(length / 7)
        for i in 0..<dashCount {
            let t = (Float(i) + 0.5) / Float(max(dashCount, 1))
            let dash = makeNode(geometry: SCNPlane(width: 0.35, height: 2.6),
                                material: Palette.roadLine,
                                position: SCNVector3(0, 0.02, -length / 2 + t * length))
            dash.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
            dash.castsShadow = false
            roadHolder.addChildNode(dash)
        }
    }

    private func addLamp(at position: SCNVector3) {
        let lamp = SCNNode()
        lamp.position = position
        let pole = makeNode(geometry: SCNCylinder(radius: 0.09, height: 5.2),
                            material: Palette.metalPole,
                            position: SCNVector3(0, 2.6, 0))
        lamp.addChildNode(pole)
        let head = makeNode(geometry: SCNSphere(radius: 0.32),
                            material: Palette.lampGlow,
                            position: SCNVector3(0, 5.35, 0))
        lamp.addChildNode(head)
        scene.rootNode.addChildNode(lamp)
        obstacles.append(Obstacle(x: position.x, z: position.z, radius: 0.45))
    }

    private func addSign(at position: SCNVector3, yaw: Float, text: String) {
        let sign = SCNNode()
        sign.position = position
        sign.rotation = SCNVector4(0, 1, 0, yaw)
        for x in [Float(-1.1), Float(1.1)] {
            let post = makeNode(geometry: SCNCylinder(radius: 0.07, height: 2.6),
                                material: Palette.metalPole,
                                position: SCNVector3(x, 1.3, 0))
            sign.addChildNode(post)
        }
        let boardMaterial = SCNMaterial()
        boardMaterial.lightingModel = .physicallyBased
        boardMaterial.diffuse.contents = makeSignTexture(text: text)
        boardMaterial.roughness.contents = 0.6
        let board = SCNNode(geometry: SCNBox(width: 3.4, height: 1.25, length: 0.12, chamferRadius: 0.05))
        board.geometry?.materials = [boardMaterial]
        board.position = SCNVector3(0, 2.9, 0)
        sign.addChildNode(board)
        scene.rootNode.addChildNode(sign)
        obstacles.append(Obstacle(x: position.x, z: position.z, radius: 0.8))
    }

    private func makeSignTexture(text: String) -> UIImage {
        let size = CGSize(width: 512, height: 188)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { context in
            UIColor(red: 0.12, green: 0.45, blue: 0.3, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setStroke()
            let border = UIBezierPath(rect: CGRect(x: 10, y: 10, width: size.width - 20, height: size.height - 20))
            border.lineWidth = 6
            border.stroke()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 92, weight: .heavy),
                .foregroundColor: UIColor.white
            ]
            let textSize = (text as NSString).size(withAttributes: attributes)
            let origin = CGPoint(x: (size.width - textSize.width) / 2,
                                 y: (size.height - textSize.height) / 2)
            (text as NSString).draw(at: origin, withAttributes: attributes)
        }
    }

    // MARK: - Zones

    /// Village / rest stop around the crossroads at (0, 70).
    private func buildVillage() {
        let houses: [(Float, Float, Float, SCNMaterial, SCNMaterial)] = [
            (-16, 52, 0.2, Palette.wallCream, Palette.roofRed),
            (17, 50, -0.15, Palette.wallWhite, Palette.roofBrown),
            (-19, 88, -0.1, Palette.wallClay, Palette.roofBrown),
            (18, 90, 0.25, Palette.wallCream, Palette.roofRed),
            (-30, 68, 1.35, Palette.wallWhite, Palette.roofRed),
            (31, 72, -1.5, Palette.wallClay, Palette.roofBrown),
            (-14, 108, 0.05, Palette.wallCream, Palette.roofBrown),
            (15, 112, -0.2, Palette.wallWhite, Palette.roofRed)
        ]
        for house in houses {
            addHouse(at: SCNVector3(house.0, 0, house.1), yaw: house.2,
                     wall: house.3, roof: house.4)
        }

        // Rest-stop canopy with fuel pumps beside the road.
        let canopy = SCNNode()
        canopy.position = SCNVector3(13, 0, 66)
        for dx in [Float(-4), Float(4)] {
            for dz in [Float(-3), Float(3)] {
                let post = makeNode(geometry: SCNCylinder(radius: 0.14, height: 4.6),
                                    material: Palette.metalPole,
                                    position: SCNVector3(dx, 2.3, dz))
                canopy.addChildNode(post)
            }
        }
        let roofSlab = makeNode(geometry: SCNBox(width: 10, height: 0.35, length: 8, chamferRadius: 0.1),
                                material: Palette.roofRed,
                                position: SCNVector3(0, 4.8, 0))
        canopy.addChildNode(roofSlab)
        for dx in [Float(-1.8), Float(1.8)] {
            let pump = makeNode(geometry: SCNBox(width: 0.9, height: 1.7, length: 0.7, chamferRadius: 0.08),
                                material: Palette.wallWhite,
                                position: SCNVector3(dx, 0.85, 0))
            canopy.addChildNode(pump)
            let screen = makeNode(geometry: SCNBox(width: 0.6, height: 0.5, length: 0.06, chamferRadius: 0.02),
                                  material: Palette.windowDark,
                                  position: SCNVector3(dx, 1.25, 0.38))
            canopy.addChildNode(screen)
        }
        scene.rootNode.addChildNode(canopy)
        obstacles.append(Obstacle(x: 13, z: 66, radius: 3.2))

        // Tents and a campfire ring south of the village.
        addTent(at: SCNVector3(-24, 0, 122), yaw: 0.4)
        addTent(at: SCNVector3(-16, 0, 130), yaw: -0.3)
        addTent(at: SCNVector3(24, 0, 128), yaw: 2.8)
        for i in 0..<8 {
            let angle = Float(i) / 8 * Float.pi * 2
            let stone = makeNode(geometry: SCNSphere(radius: 0.32),
                                 material: Palette.rockDark,
                                 position: SCNVector3(-20 + sinf(angle) * 1.5, 0.18, 126 + cosf(angle) * 1.5))
            stone.scale = SCNVector3(1, 0.6, 1)
            scene.rootNode.addChildNode(stone)
        }
        let fireMaterial = SCNMaterial()
        fireMaterial.lightingModel = .constant
        fireMaterial.diffuse.contents = UIColor(red: 1.0, green: 0.55, blue: 0.15, alpha: 1)
        let fire = SCNNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.55, height: 1.1))
        fire.geometry?.materials = [fireMaterial]
        fire.position = SCNVector3(-20, 0.55, 126)
        scene.rootNode.addChildNode(fire)
        obstacles.append(Obstacle(x: -20, z: 126, radius: 1.6))

        // Parked pickup-style truck (original, simple shapes).
        addTruck(at: SCNVector3(9, 0, 84), yaw: 0.12, color: Palette.shirt)
        addTruck(at: SCNVector3(-11, 0, 44), yaw: Float.pi - 0.08,
                 color: makeMaterial(color: UIColor(red: 0.75, green: 0.3, blue: 0.22, alpha: 1)))
    }

    private func addHouse(at position: SCNVector3, yaw: Float, wall: SCNMaterial, roof: SCNMaterial) {
        let house = SCNNode()
        house.position = position
        house.rotation = SCNVector4(0, 1, 0, yaw)

        let body = makeNode(geometry: SCNBox(width: 8, height: 4.4, length: 7, chamferRadius: 0.08),
                            material: wall,
                            position: SCNVector3(0, 2.2, 0))
        house.addChildNode(body)

        // Pitched roof from two slabs.
        for side in [Float(-1), Float(1)] {
            let slab = makeNode(geometry: SCNBox(width: 5.2, height: 0.28, length: 7.8, chamferRadius: 0.06),
                                material: roof,
                                position: SCNVector3(side * 2.05, 5.35, 0))
            slab.rotation = SCNVector4(0, 0, 1, side * 0.62)
            house.addChildNode(slab)
        }

        let door = makeNode(geometry: SCNBox(width: 1.3, height: 2.6, length: 0.12, chamferRadius: 0.04),
                            material: Palette.wood,
                            position: SCNVector3(0, 1.3, 3.56))
        house.addChildNode(door)
        for x in [Float(-2.4), Float(2.4)] {
            let window = makeNode(geometry: SCNBox(width: 1.4, height: 1.3, length: 0.1, chamferRadius: 0.04),
                                  material: Palette.windowDark,
                                  position: SCNVector3(x, 2.7, 3.56))
            house.addChildNode(window)
        }
        scene.rootNode.addChildNode(house)
        obstacles.append(Obstacle(x: position.x, z: position.z, radius: 5.2))
    }

    private func addTent(at position: SCNVector3, yaw: Float) {
        let tent = SCNNode()
        tent.position = position
        tent.rotation = SCNVector4(0, 1, 0, yaw)
        for side in [Float(-1), Float(1)] {
            let panel = makeNode(geometry: SCNBox(width: 3.4, height: 0.12, length: 4.6, chamferRadius: 0.03),
                                 material: Palette.tentCanvas,
                                 position: SCNVector3(side * 1.35, 1.45, 0))
            panel.rotation = SCNVector4(0, 0, 1, side * 0.85)
            tent.addChildNode(panel)
            let stripe = makeNode(geometry: SCNBox(width: 3.45, height: 0.14, length: 0.7, chamferRadius: 0.03),
                                  material: Palette.tentStripe,
                                  position: SCNVector3(side * 1.35, 1.47, 0))
            stripe.rotation = SCNVector4(0, 0, 1, side * 0.85)
            tent.addChildNode(stripe)
        }
        scene.rootNode.addChildNode(tent)
        obstacles.append(Obstacle(x: position.x, z: position.z, radius: 2.8))
    }

    private func addTruck(at position: SCNVector3, yaw: Float, color: SCNMaterial) {
        let truck = SCNNode()
        truck.position = position
        truck.rotation = SCNVector4(0, 1, 0, yaw)

        let bed = makeNode(geometry: SCNBox(width: 2.1, height: 0.9, length: 5.4, chamferRadius: 0.12),
                           material: color,
                           position: SCNVector3(0, 1.05, 0))
        truck.addChildNode(bed)
        let cab = makeNode(geometry: SCNBox(width: 2.0, height: 1.25, length: 1.9, chamferRadius: 0.16),
                           material: color,
                           position: SCNVector3(0, 1.95, 1.35))
        truck.addChildNode(cab)
        let windshield = makeNode(geometry: SCNBox(width: 1.8, height: 0.8, length: 0.08, chamferRadius: 0.03),
                                  material: Palette.windowDark,
                                  position: SCNVector3(0, 2.1, 2.32))
        truck.addChildNode(windshield)
        for dx in [Float(-1.02), Float(1.02)] {
            for dz in [Float(-1.8), Float(1.8)] {
                let wheel = makeNode(geometry: SCNCylinder(radius: 0.52, height: 0.36),
                                     material: Palette.black,
                                     position: SCNVector3(dx, 0.52, dz))
                wheel.rotation = SCNVector4(0, 0, 1, Float.pi / 2)
                truck.addChildNode(wheel)
            }
        }
        scene.rootNode.addChildNode(truck)
        obstacles.append(Obstacle(x: position.x, z: position.z, radius: 3.0))
    }

    /// Oasis with a pond, palms and grass at (-100, -75).
    private func buildOasis() {
        let center = SCNVector3(-100, 0, -75)

        let grassDisc = makeNode(geometry: SCNCylinder(radius: 30, height: 0.06),
                                 material: Palette.grass,
                                 position: SCNVector3(center.x, 0.03, center.z))
        grassDisc.scale = SCNVector3(1, 1, 0.82)
        grassDisc.castsShadow = false
        scene.rootNode.addChildNode(grassDisc)

        let pond = makeNode(geometry: SCNCylinder(radius: 15, height: 0.1),
                            material: Palette.water,
                            position: SCNVector3(center.x, 0.08, center.z))
        pond.scale = SCNVector3(1, 1, 0.75)
        pond.castsShadow = false
        scene.rootNode.addChildNode(pond)
        obstacles.append(Obstacle(x: center.x, z: center.z, radius: 13.5))

        for i in 0..<16 {
            let angle = Float(i) / 16 * Float.pi * 2 + Float.random(in: -0.12...0.12)
            let radius = Float.random(in: 18...27)
            let pos = SCNVector3(center.x + sinf(angle) * radius, 0, center.z + cosf(angle) * radius * 0.82)
            scene.rootNode.addChildNode(makePalm(at: pos))
            obstacles.append(Obstacle(x: pos.x, z: pos.z, radius: 0.8))
        }
        for _ in 0..<26 {
            let angle = Float.random(in: 0...(Float.pi * 2))
            let radius = Float.random(in: 16...29)
            let pos = SCNVector3(center.x + sinf(angle) * radius, 0, center.z + cosf(angle) * radius * 0.82)
            let tuft = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.55, height: 1.0),
                                material: Palette.grass,
                                position: SCNVector3(pos.x, 0.5, pos.z))
            scene.rootNode.addChildNode(tuft)
        }
    }

    private func makePalm(at position: SCNVector3) -> SCNNode {
        let palm = SCNNode()
        palm.position = position
        let lean = Float.random(in: -0.14...0.14)
        let trunk = makeNode(geometry: SCNCylinder(radius: 0.3, height: 7.5),
                             material: Palette.palmTrunk,
                             position: SCNVector3(0, 3.75, 0))
        trunk.rotation = SCNVector4(0, 0, 1, lean)
        palm.addChildNode(trunk)

        let topX = -sinf(lean) * 7.5
        for i in 0..<7 {
            let angle = Float(i) / 7 * Float.pi * 2
            let frond = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.55, height: 4.4),
                                 material: Palette.palmLeaf,
                                 position: SCNVector3(topX + sinf(angle) * 1.7, 7.9, cosf(angle) * 1.7))
            frond.scale = SCNVector3(1, 1, 0.35)
            frond.rotation = SCNVector4(cosf(angle) * 1.15, 0, -sinf(angle) * 1.15, 1)
            palm.addChildNode(frond)
        }
        for i in 0..<4 {
            let date = makeNode(geometry: SCNSphere(radius: 0.34),
                                material: Palette.dhabStripe,
                                position: SCNVector3(topX + Float.random(in: -0.5...0.5),
                                                     7.15,
                                                     Float.random(in: -0.5...0.5)))
            palm.addChildNode(date)
            _ = i
        }
        return palm
    }

    /// Rocky mountains and plateaus along the north and west edges.
    private func buildMountains() {
        let peaks: [(Float, Float, Float, Float)] = [
            (-150, -165, 46, 34), (-95, -180, 55, 42), (-35, -172, 42, 30),
            (30, -182, 58, 44), (95, -170, 48, 36), (155, -160, 52, 38),
            (-178, -95, 44, 32), (-182, -25, 50, 36), (-175, 45, 42, 30),
            (172, -95, 40, 28), (180, 20, 46, 33), (168, 105, 42, 29),
            (-160, 150, 48, 34), (150, 165, 54, 38)
        ]
        for peak in peaks {
            let mountain = makeNode(
                geometry: SCNCone(topRadius: CGFloat(peak.2 * 0.16),
                                  bottomRadius: CGFloat(peak.2),
                                  height: CGFloat(peak.3)),
                material: Palette.mountain,
                position: SCNVector3(peak.0, peak.3 / 2 - 1.5, peak.1)
            )
            mountain.scale = SCNVector3(1, 1, Float.random(in: 0.75...0.95))
            mountain.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            scene.rootNode.addChildNode(mountain)
            obstacles.append(Obstacle(x: peak.0, z: peak.1, radius: peak.2 * 0.72))
        }

        // Flat-topped plateaus in the rocky south-east.
        let plateaus: [(Float, Float, Float, Float)] = [
            (105, 118, 20, 9), (138, 88, 15, 7), (82, 148, 17, 8), (-128, 96, 16, 7)
        ]
        for plateau in plateaus {
            let mesa = makeNode(
                geometry: SCNCylinder(radius: CGFloat(plateau.2), height: CGFloat(plateau.3)),
                material: Palette.rock,
                position: SCNVector3(plateau.0, plateau.3 / 2 - 0.4, plateau.1)
            )
            mesa.scale = SCNVector3(1, 1, 0.8)
            scene.rootNode.addChildNode(mesa)
            obstacles.append(Obstacle(x: plateau.0, z: plateau.1, radius: plateau.2 * 0.92))
        }
    }

    /// Big smooth dunes in the east.
    private func buildDunes() {
        for _ in 0..<30 {
            let x = Float.random(in: 55...175)
            let z = Float.random(in: -140...40)
            if abs(z - 70) < 14 { continue }
            let dune = makeNode(geometry: SCNSphere(radius: 1),
                                material: Bool.random() ? Palette.sandDark : Palette.sandLight,
                                position: SCNVector3(x, -0.8, z))
            dune.scale = SCNVector3(Float.random(in: 12...26),
                                    Float.random(in: 2.2...4.6),
                                    Float.random(in: 7...14))
            dune.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            dune.castsShadow = false
            scene.rootNode.addChildNode(dune)
        }
        // A few dunes elsewhere for silhouette variety.
        for _ in 0..<12 {
            let pos = randomWorldPosition(margin: 25)
            if abs(pos.x) < 16 || abs(pos.z - 70) < 14 { continue }
            let dune = makeNode(geometry: SCNSphere(radius: 1),
                                material: Palette.sandDark,
                                position: SCNVector3(pos.x, -0.7, pos.z))
            dune.scale = SCNVector3(Float.random(in: 9...18),
                                    Float.random(in: 1.6...3.2),
                                    Float.random(in: 6...11))
            dune.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            dune.castsShadow = false
            scene.rootNode.addChildNode(dune)
        }
    }

    /// Scattered ghaf trees, rocks and bushes across the whole map.
    private func buildScatter() {
        for _ in 0..<34 {
            let pos = randomWorldPosition(margin: 14)
            if isOnRoad(pos) || pos.distanceXZ(to: SCNVector3(-100, 0, -75)) < 34 { continue }
            scene.rootNode.addChildNode(makeTree(at: pos))
            obstacles.append(Obstacle(x: pos.x, z: pos.z, radius: 0.9))
        }
        for _ in 0..<90 {
            let pos = randomWorldPosition(margin: 8)
            if isOnRoad(pos) { continue }
            let rock = makeNode(
                geometry: SCNSphere(radius: CGFloat(Float.random(in: 0.4...1.5))),
                material: Bool.random() ? Palette.rock : Palette.rockDark,
                position: SCNVector3(pos.x, 0.3, pos.z)
            )
            rock.scale = SCNVector3(1, Float.random(in: 0.5...0.8), Float.random(in: 0.7...1.1))
            rock.rotation = SCNVector4(0, 1, 0, Float.random(in: 0...Float.pi))
            scene.rootNode.addChildNode(rock)
        }
        for _ in 0..<80 {
            let pos = randomWorldPosition(margin: 8)
            if isOnRoad(pos) { continue }
            let bush = SCNNode()
            bush.position = pos
            for _ in 0..<3 {
                let blob = makeNode(geometry: SCNSphere(radius: CGFloat(Float.random(in: 0.35...0.65))),
                                    material: Palette.bush,
                                    position: SCNVector3(Float.random(in: -0.45...0.45),
                                                         Float.random(in: 0.4...0.8),
                                                         Float.random(in: -0.45...0.45)))
                blob.scale = SCNVector3(1, 0.65, 1)
                bush.addChildNode(blob)
            }
            scene.rootNode.addChildNode(bush)
        }
        // Dry grass tufts.
        for _ in 0..<70 {
            let pos = randomWorldPosition(margin: 8)
            if isOnRoad(pos) { continue }
            let tuft = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.4, height: 0.85),
                                material: Palette.bush,
                                position: SCNVector3(pos.x, 0.42, pos.z))
            tuft.castsShadow = false
            scene.rootNode.addChildNode(tuft)
        }
    }

    private func isOnRoad(_ pos: SCNVector3) -> Bool {
        if abs(pos.x) < 7.5 { return true }
        if abs(pos.z - 70) < 7 { return true }
        if pos.distanceXZ(to: SCNVector3(0, 0, 70)) < 26 { return true }
        return false
    }

    func randomWorldPosition(margin: Float) -> SCNVector3 {
        let limit = worldHalf - margin
        return SCNVector3(Float.random(in: -limit...limit), 0, Float.random(in: -limit...limit))
    }

    private func makeTree(at position: SCNVector3) -> SCNNode {
        let tree = SCNNode()
        tree.position = position
        let scale = Float.random(in: 0.9...1.35)
        tree.scale = SCNVector3(scale, scale, scale)

        let trunk = makeNode(geometry: SCNCylinder(radius: 0.3, height: 3.6),
                             material: Palette.trunk,
                             position: SCNVector3(0, 1.8, 0))
        trunk.rotation = SCNVector4(0, 0, 1, 0.1)
        tree.addChildNode(trunk)

        for i in 0..<4 {
            let angle = Float(i) * Float.pi / 2
            let canopy = makeNode(
                geometry: SCNSphere(radius: 1.85),
                material: Palette.canopy,
                position: SCNVector3(sinf(angle) * 1.2, 4.2 + Float(i % 2) * 0.4, cosf(angle) * 1.2)
            )
            canopy.scale = SCNVector3(1.3, 0.42, 1.3)
            tree.addChildNode(canopy)
        }
        return tree
    }

    private func buildBurrows() {
        var spots: [SCNVector3] = []
        // Burrows clustered near each zone so dhabs have somewhere to flee.
        let clusters: [SCNVector3] = [
            SCNVector3(45, 0, 20), SCNVector3(-55, 0, 10), SCNVector3(90, 0, -60),
            SCNVector3(-70, 0, -35), SCNVector3(30, 0, -110), SCNVector3(-35, 0, 140),
            SCNVector3(120, 0, 45), SCNVector3(-130, 0, -120), SCNVector3(65, 0, 140),
            SCNVector3(-120, 0, 40), SCNVector3(140, 0, -110), SCNVector3(0, 0, -55)
        ]
        for cluster in clusters {
            for _ in 0..<3 {
                spots.append(SCNVector3(cluster.x + Float.random(in: -14...14), 0,
                                        cluster.z + Float.random(in: -14...14)))
            }
        }
        burrowPositions = spots

        for spot in spots {
            let burrow = SCNNode()
            burrow.position = spot

            let mound = makeNode(geometry: SCNSphere(radius: 1.9),
                                 material: Palette.sandDark,
                                 position: SCNVector3(0, -0.7, -1.1))
            mound.scale = SCNVector3(1.25, 0.55, 1)
            burrow.addChildNode(mound)

            let hole = makeNode(geometry: SCNCylinder(radius: 1.05, height: 0.03),
                                material: Palette.burrowDark,
                                position: SCNVector3(0, 0.04, 0.3))
            hole.castsShadow = false
            burrow.addChildNode(hole)

            let rim = makeNode(geometry: SCNTorus(ringRadius: 1.05, pipeRadius: 0.2),
                               material: Palette.sandDark,
                               position: SCNVector3(0, 0.06, 0.3))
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
        player.position = SCNVector3(0, 0, 70)

        func makeLeg(x: Float) -> SCNNode {
            let hip = SCNNode()
            hip.position = SCNVector3(x, 0.98, 0)
            let leg = makeNode(geometry: SCNCapsule(capRadius: 0.17, height: 0.98),
                               material: Palette.pants,
                               position: SCNVector3(0, -0.46, 0))
            hip.addChildNode(leg)
            let boot = makeNode(geometry: SCNBox(width: 0.28, height: 0.17, length: 0.48, chamferRadius: 0.05),
                                material: Palette.trunk,
                                position: SCNVector3(0, -0.9, 0.09))
            hip.addChildNode(boot)
            return hip
        }
        leftLeg = makeLeg(x: -0.23)
        rightLeg = makeLeg(x: 0.23)
        player.addChildNode(leftLeg)
        player.addChildNode(rightLeg)

        let torso = makeNode(geometry: SCNCapsule(capRadius: 0.44, height: 1.18),
                             material: Palette.shirt,
                             position: SCNVector3(0, 1.58, 0))
        torso.scale = SCNVector3(1, 1, 0.78)
        player.addChildNode(torso)

        let belt = makeNode(geometry: SCNCylinder(radius: 0.46, height: 0.19),
                            material: Palette.trunk,
                            position: SCNVector3(0, 1.1, 0))
        belt.scale = SCNVector3(1, 1, 0.78)
        player.addChildNode(belt)

        // Small backpack for the open-world traveller look.
        let pack = makeNode(geometry: SCNBox(width: 0.62, height: 0.85, length: 0.34, chamferRadius: 0.12),
                            material: Palette.roofRed,
                            position: SCNVector3(0, 1.72, -0.48))
        player.addChildNode(pack)

        func makeArm(x: Float) -> SCNNode {
            let shoulder = SCNNode()
            shoulder.position = SCNVector3(x, 1.98, 0)
            let arm = makeNode(geometry: SCNCapsule(capRadius: 0.15, height: 0.88),
                               material: Palette.shirt,
                               position: SCNVector3(0, -0.39, 0))
            shoulder.addChildNode(arm)
            let hand = makeNode(geometry: SCNSphere(radius: 0.16),
                                material: Palette.skin,
                                position: SCNVector3(0, -0.85, 0))
            shoulder.addChildNode(hand)
            return shoulder
        }
        leftArm = makeArm(x: -0.58)
        rightArm = makeArm(x: 0.58)
        player.addChildNode(leftArm)
        player.addChildNode(rightArm)

        let head = makeNode(geometry: SCNSphere(radius: 0.37),
                            material: Palette.skin,
                            position: SCNVector3(0, 2.5, 0))
        player.addChildNode(head)

        let brim = makeNode(geometry: SCNCylinder(radius: 0.6, height: 0.07),
                            material: Palette.hat,
                            position: SCNVector3(0, 2.74, 0))
        player.addChildNode(brim)
        let crown = makeNode(geometry: SCNCylinder(radius: 0.35, height: 0.36),
                             material: Palette.hat,
                             position: SCNVector3(0, 2.93, 0))
        player.addChildNode(crown)

        for x in [Float(-0.13), Float(0.13)] {
            let eye = makeNode(geometry: SCNSphere(radius: 0.045),
                               material: Palette.black,
                               position: SCNVector3(x, 2.55, 0.34))
            player.addChildNode(eye)
        }

        // Net held in the right hand, pointing forward (+Z).
        let net = SCNNode()
        net.position = SCNVector3(0.58, 1.3, 0.25)
        let handle = makeNode(geometry: SCNCylinder(radius: 0.045, height: 1.8),
                              material: Palette.wood,
                              position: SCNVector3(0, 0, 0.8))
        handle.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        net.addChildNode(handle)

        let ring = makeNode(geometry: SCNTorus(ringRadius: 0.68, pipeRadius: 0.05),
                            material: Palette.netRing,
                            position: SCNVector3(0, 0.05, 1.78))
        net.addChildNode(ring)

        let meshMaterial = SCNMaterial()
        meshMaterial.lightingModel = .constant
        meshMaterial.diffuse.contents = UIColor.white.withAlphaComponent(0.3)
        meshMaterial.isDoubleSided = true
        let mesh = SCNNode(geometry: SCNCylinder(radius: 0.66, height: 0.01))
        mesh.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        mesh.geometry?.materials = [meshMaterial]
        mesh.position = SCNVector3(0, 0.05, 1.79)
        mesh.castsShadow = false
        net.addChildNode(mesh)

        netNode = net
        player.addChildNode(net)

        // Soft dust kicked up while moving (birth rate driven by the loop).
        let dust = SCNParticleSystem()
        dust.birthRate = 0
        dust.particleLifeSpan = 0.7
        dust.particleVelocity = 1.4
        dust.particleVelocityVariation = 0.7
        dust.spreadingAngle = 55
        dust.particleSize = 0.32
        dust.particleColor = UIColor(red: 0.93, green: 0.8, blue: 0.58, alpha: 0.5)
        dust.emitterShape = SCNSphere(radius: 0.35)
        let dustNode = SCNNode()
        dustNode.position = SCNVector3(0, 0.15, -0.3)
        dustNode.addParticleSystem(dust)
        player.addChildNode(dustNode)
        dustSystem = dust

        playerNode = player
        scene.rootNode.addChildNode(player)
    }

    /// Bouncing arrow above the nearest dhab so it is easy to spot.
    private func buildMarker() {
        let marker = SCNNode()
        let cone = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.42, height: 0.95),
                            material: Palette.markerOrange,
                            position: SCNVector3(0, 0, 0))
        cone.rotation = SCNVector4(1, 0, 0, Float.pi)
        cone.castsShadow = false
        marker.addChildNode(cone)
        marker.isHidden = true
        markerNode = marker
        scene.rootNode.addChildNode(marker)
    }

    // MARK: - Dhab model (bigger, clearer colours, striped back)

    func makeDhabNode(golden: Bool) -> (node: SCNNode, legs: [SCNNode], tail: SCNNode) {
        let bodyMaterial = golden ? Palette.golden : Palette.dhabBody
        let darkMaterial = golden ? Palette.golden : Palette.dhabDark
        let stripeMaterial = golden ? Palette.golden : Palette.dhabStripe

        let root = SCNNode()

        let body = makeNode(geometry: SCNSphere(radius: 0.62),
                            material: bodyMaterial,
                            position: SCNVector3(0, 0.4, 0))
        body.scale = SCNVector3(0.98, 0.5, 1.5)
        root.addChildNode(body)

        let belly = makeNode(geometry: SCNSphere(radius: 0.56),
                             material: golden ? Palette.golden : Palette.dhabBelly,
                             position: SCNVector3(0, 0.28, 0.06))
        belly.scale = SCNVector3(0.82, 0.36, 1.3)
        root.addChildNode(belly)

        // Bright back stripes so dhabs stand out against the sand.
        for i in 0..<4 {
            let z = Float(0.45) - Float(i) * 0.38
            let stripe = makeNode(geometry: SCNTorus(ringRadius: 0.52, pipeRadius: 0.09),
                                  material: stripeMaterial,
                                  position: SCNVector3(0, 0.42, z))
            stripe.scale = SCNVector3(1, 0.62, 1)
            root.addChildNode(stripe)
        }

        let head = makeNode(geometry: SCNSphere(radius: 0.38),
                            material: bodyMaterial,
                            position: SCNVector3(0, 0.5, 0.95))
        head.scale = SCNVector3(0.95, 0.78, 1)
        root.addChildNode(head)

        let snout = makeNode(geometry: SCNBox(width: 0.46, height: 0.26, length: 0.44, chamferRadius: 0.1),
                             material: darkMaterial,
                             position: SCNVector3(0, 0.42, 1.32))
        root.addChildNode(snout)

        for x in [Float(-0.22), Float(0.22)] {
            let eye = makeNode(geometry: SCNSphere(radius: 0.085),
                               material: Palette.black,
                               position: SCNVector3(x, 0.66, 1.14))
            root.addChildNode(eye)
            let brow = makeNode(geometry: SCNSphere(radius: 0.11),
                                material: stripeMaterial,
                                position: SCNVector3(x, 0.76, 1.08))
            brow.scale = SCNVector3(1, 0.5, 1)
            root.addChildNode(brow)
        }

        for i in 0..<6 {
            let z = Float(0.62) - Float(i) * 0.27
            let spike = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.1, height: 0.28),
                                 material: darkMaterial,
                                 position: SCNVector3(0, 0.72, z))
            root.addChildNode(spike)
        }

        let tail = SCNNode()
        tail.position = SCNVector3(0, 0.4, -0.85)
        for i in 0..<5 {
            let segment = makeNode(
                geometry: SCNCone(topRadius: 0.02,
                                  bottomRadius: CGFloat(0.3 - Float(i) * 0.045),
                                  height: 0.48),
                material: i % 2 == 0 ? darkMaterial : stripeMaterial,
                position: SCNVector3(0, 0, -Float(i) * 0.38 - 0.17)
            )
            segment.rotation = SCNVector4(1, 0, 0, -Float.pi / 2)
            segment.scale = SCNVector3(1.18, 1, 0.55)
            tail.addChildNode(segment)

            let tailSpike = makeNode(geometry: SCNCone(topRadius: 0, bottomRadius: 0.08, height: 0.22),
                                     material: darkMaterial,
                                     position: SCNVector3(0, 0.18, -Float(i) * 0.38 - 0.17))
            tail.addChildNode(tailSpike)
        }
        root.addChildNode(tail)

        var legs: [SCNNode] = []
        let legSpots: [(Float, Float)] = [(-0.56, 0.62), (0.56, 0.62), (-0.58, -0.62), (0.58, -0.62)]
        for spot in legSpots {
            let legPivot = SCNNode()
            legPivot.position = SCNVector3(spot.0, 0.34, spot.1)
            let leg = makeNode(geometry: SCNCapsule(capRadius: 0.13, height: 0.48),
                               material: darkMaterial,
                               position: SCNVector3(0, -0.16, 0))
            legPivot.addChildNode(leg)
            let foot = makeNode(geometry: SCNBox(width: 0.26, height: 0.1, length: 0.4, chamferRadius: 0.04),
                                material: darkMaterial,
                                position: SCNVector3(0, -0.34, 0.09))
            legPivot.addChildNode(foot)
            root.addChildNode(legPivot)
            legs.append(legPivot)
        }

        return (root, legs, tail)
    }
}

extension GameController {

    // MARK: - Weapons (attached to the player, toggled by selection)

    func buildWeapons() {
        // Rifle.
        let rifle = SCNNode()
        rifle.position = SCNVector3(0.42, 1.62, 0.55)
        let rifleBody = makeNode(geometry: SCNBox(width: 0.13, height: 0.22, length: 1.25, chamferRadius: 0.04),
                                 material: Palette.wood,
                                 position: SCNVector3(0, 0, 0.25))
        rifle.addChildNode(rifleBody)
        let rifleBarrel = makeNode(geometry: SCNCylinder(radius: 0.035, height: 0.85),
                                   material: Palette.black,
                                   position: SCNVector3(0, 0.07, 1.15))
        rifleBarrel.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        rifle.addChildNode(rifleBarrel)
        let rifleMag = makeNode(geometry: SCNBox(width: 0.1, height: 0.34, length: 0.2, chamferRadius: 0.03),
                                material: Palette.black,
                                position: SCNVector3(0, -0.24, 0.45))
        rifleMag.rotation = SCNVector4(1, 0, 0, 0.25)
        rifle.addChildNode(rifleMag)
        rifle.isHidden = true
        rifleNode = rifle
        playerNode.addChildNode(rifle)

        // Sniper rifle with scope.
        let sniper = SCNNode()
        sniper.position = SCNVector3(0.42, 1.66, 0.55)
        let sniperBody = makeNode(geometry: SCNBox(width: 0.12, height: 0.2, length: 1.7, chamferRadius: 0.04),
                                  material: Palette.black,
                                  position: SCNVector3(0, 0, 0.45))
        sniper.addChildNode(sniperBody)
        let sniperBarrel = makeNode(geometry: SCNCylinder(radius: 0.03, height: 1.0),
                                    material: Palette.black,
                                    position: SCNVector3(0, 0.05, 1.65))
        sniperBarrel.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        sniper.addChildNode(sniperBarrel)
        let scope = makeNode(geometry: SCNCylinder(radius: 0.07, height: 0.42),
                             material: Palette.black,
                             position: SCNVector3(0, 0.2, 0.55))
        scope.rotation = SCNVector4(1, 0, 0, Float.pi / 2)
        sniper.addChildNode(scope)
        sniper.isHidden = true
        sniperNode = sniper
        playerNode.addChildNode(sniper)
    }

    // MARK: - Vehicles

    func buildVehicles() {
        let silver = makeMaterial(color: UIColor(red: 0.78, green: 0.8, blue: 0.84, alpha: 1),
                                  roughness: 0.35, metalness: 0.35)
        let blue = makeMaterial(color: UIColor(red: 0.16, green: 0.34, blue: 0.66, alpha: 1),
                                roughness: 0.35, metalness: 0.3)
        let white = makeMaterial(color: UIColor(red: 0.95, green: 0.95, blue: 0.94, alpha: 1),
                                 roughness: 0.4, metalness: 0.2)
        let sandColor = makeMaterial(color: UIColor(red: 0.8, green: 0.68, blue: 0.48, alpha: 1),
                                     roughness: 0.45, metalness: 0.2)

        // Drivable cars parked in the village (original generic designs).
        addVehicle(kind: .sedan, name: "سيدان كبيرة", color: silver,
                   at: SCNVector3(3.2, 0, 58), heading: Float.pi)
        addVehicle(kind: .suv, name: "جيب دفع رباعي", color: white,
                   at: SCNVector3(-3.4, 0, 82), heading: 0)
        addVehicle(kind: .pickup, name: "وانيت", color: blue,
                   at: SCNVector3(14, 0, 76), heading: Float.pi / 2)
        addVehicle(kind: .suv, name: "جيب دفع رباعي", color: sandColor,
                   at: SCNVector3(-88, 0, -48), heading: 0.6)
        addVehicle(kind: .sedan, name: "سيدان كبيرة", color: blue,
                   at: SCNVector3(3.2, 0, -38), heading: Float.pi)

        // Simple traffic driving the north-south road.
        let trafficA = addVehicle(kind: .sedan, name: "سيارة عابرة", color: white,
                                  at: SCNVector3(2.1, 0, -120), heading: 0)
        trafficA.isTraffic = true
        trafficA.trafficLane = 2.1
        trafficA.trafficDirection = 1
        trafficA.speed = 13
        let trafficB = addVehicle(kind: .suv, name: "سيارة عابرة", color: sandColor,
                                  at: SCNVector3(-2.1, 0, 140), heading: Float.pi)
        trafficB.isTraffic = true
        trafficB.trafficLane = -2.1
        trafficB.trafficDirection = -1
        trafficB.speed = 12
    }

    @discardableResult
    func addVehicle(kind: VehicleKind, name: String, color: SCNMaterial,
                    at position: SCNVector3, heading: Float) -> Vehicle {
        let root = SCNNode()
        root.position = position
        root.rotation = SCNVector4(0, 1, 0, heading)
        let body = SCNNode()
        root.addChildNode(body)

        let isSUV = kind == .suv
        let isPickup = kind == .pickup
        let bodyHeight: Float = isSUV ? 1.15 : 0.78
        let bodyY: Float = isSUV ? 1.02 : 0.82
        let length: Float = isSUV ? 5.1 : 5.5
        let width: Float = isSUV ? 2.25 : 2.1

        let lower = makeNode(geometry: SCNBox(width: CGFloat(width), height: CGFloat(bodyHeight),
                                              length: CGFloat(length), chamferRadius: 0.22),
                             material: color,
                             position: SCNVector3(0, bodyY, 0))
        body.addChildNode(lower)

        if isPickup {
            let cab = makeNode(geometry: SCNBox(width: 2.0, height: 1.05, length: 1.9, chamferRadius: 0.2),
                               material: color,
                               position: SCNVector3(0, 1.72, 1.15))
            body.addChildNode(cab)
            let bedWalls = makeNode(geometry: SCNBox(width: 2.05, height: 0.55, length: 2.5, chamferRadius: 0.08),
                                    material: color,
                                    position: SCNVector3(0, 1.42, -1.35))
            body.addChildNode(bedWalls)
        } else {
            // Cabin with glass band. The sedan is long and low; the SUV tall.
            let cabinLength: Float = isSUV ? 3.1 : 2.9
            let cabinY: Float = isSUV ? 2.05 : 1.62
            let cabin = makeNode(geometry: SCNBox(width: CGFloat(width - 0.28),
                                                  height: isSUV ? 1.0 : 0.72,
                                                  length: CGFloat(cabinLength), chamferRadius: 0.24),
                                 material: Palette.windowDark,
                                 position: SCNVector3(0, cabinY, isSUV ? -0.15 : -0.25))
            body.addChildNode(cabin)
            let roof = makeNode(geometry: SCNBox(width: CGFloat(width - 0.42), height: 0.14,
                                                 length: CGFloat(cabinLength - 0.5), chamferRadius: 0.06),
                                material: color,
                                position: SCNVector3(0, cabinY + (isSUV ? 0.55 : 0.42),
                                                     isSUV ? -0.15 : -0.25))
            body.addChildNode(roof)
        }

        // Lights, grille, mirrors.
        for dx in [Float(-0.72), Float(0.72)] {
            let headlight = makeNode(geometry: SCNBox(width: 0.55, height: 0.22, length: 0.08, chamferRadius: 0.05),
                                     material: Palette.lampGlow,
                                     position: SCNVector3(dx, bodyY + 0.12, length / 2 + 0.01))
            body.addChildNode(headlight)
            let taillight = makeNode(geometry: SCNBox(width: 0.55, height: 0.2, length: 0.08, chamferRadius: 0.05),
                                     material: Palette.roofRed,
                                     position: SCNVector3(dx, bodyY + 0.14, -length / 2 - 0.01))
            body.addChildNode(taillight)
            let mirror = makeNode(geometry: SCNBox(width: 0.34, height: 0.22, length: 0.12, chamferRadius: 0.04),
                                  material: color,
                                  position: SCNVector3(dx * 1.62, isSUV ? 2.0 : 1.58, 1.15))
            body.addChildNode(mirror)
        }
        let grille = makeNode(geometry: SCNBox(width: 1.15, height: 0.34, length: 0.08, chamferRadius: 0.04),
                              material: Palette.black,
                              position: SCNVector3(0, bodyY - 0.08, length / 2 + 0.01))
        body.addChildNode(grille)

        // Wheels on steering pivots at the front.
        var wheels: [SCNNode] = []
        var frontPivots: [SCNNode] = []
        let wheelRadius: Float = isSUV ? 0.52 : 0.46
        let wheelSpots: [(Float, Float, Bool)] = [
            (-width / 2, length / 2 - 1.05, true), (width / 2, length / 2 - 1.05, true),
            (-width / 2, -length / 2 + 1.05, false), (width / 2, -length / 2 + 1.05, false)
        ]
        for spot in wheelSpots {
            let pivot = SCNNode()
            pivot.position = SCNVector3(spot.0, wheelRadius, spot.1)
            let wheel = makeNode(geometry: SCNCylinder(radius: CGFloat(wheelRadius), height: 0.36),
                                 material: Palette.black,
                                 position: SCNVector3(0, 0, 0))
            wheel.rotation = SCNVector4(0, 0, 1, Float.pi / 2)
            let hub = makeNode(geometry: SCNCylinder(radius: CGFloat(wheelRadius * 0.5), height: 0.38),
                               material: Palette.netRing,
                               position: SCNVector3(0, 0, 0))
            hub.rotation = SCNVector4(0, 0, 1, Float.pi / 2)
            let spinner = SCNNode()
            spinner.addChildNode(wheel)
            spinner.addChildNode(hub)
            pivot.addChildNode(spinner)
            root.addChildNode(pivot)
            wheels.append(spinner)
            if spot.2 {
                frontPivots.append(pivot)
            }
        }

        // Dust from the wheels while driving.
        let dust = SCNParticleSystem()
        dust.birthRate = 0
        dust.particleLifeSpan = 0.9
        dust.particleVelocity = 2.2
        dust.particleVelocityVariation = 1.0
        dust.spreadingAngle = 45
        dust.particleSize = 0.55
        dust.particleColor = UIColor(red: 0.93, green: 0.8, blue: 0.58, alpha: 0.45)
        dust.emitterShape = SCNSphere(radius: 0.5)
        let dustNode = SCNNode()
        dustNode.position = SCNVector3(0, 0.3, -length / 2)
        dustNode.addParticleSystem(dust)
        root.addChildNode(dustNode)

        scene.rootNode.addChildNode(root)
        let vehicle = Vehicle(node: root, body: body, wheels: wheels,
                              frontPivots: frontPivots, kind: kind,
                              name: name, heading: heading)
        vehicleDust[ObjectIdentifier(vehicle)] = dust
        vehicles.append(vehicle)
        return vehicle
    }

    // MARK: - Wanted targets and police

    func buildWantedTargets() {
        let outfits: [(String, UIColor, SCNVector3)] = [
            ("المطلوب أبو سيف", UIColor(red: 0.25, green: 0.25, blue: 0.3, alpha: 1), SCNVector3(48, 0, 18)),
            ("المطلوب سالم الخفي", UIColor(red: 0.5, green: 0.2, blue: 0.2, alpha: 1), SCNVector3(-58, 0, -28)),
            ("المطلوب ناصر الظل", UIColor(red: 0.2, green: 0.35, blue: 0.25, alpha: 1), SCNVector3(96, 0, 96))
        ]
        for outfit in outfits {
            let node = makePersonNode(shirtColor: outfit.1)
            node.position = outfit.2
            scene.rootNode.addChildNode(node)
            wantedTargets.append(WantedTarget(node: node, name: outfit.0, target: outfit.2))
        }
    }

    func makePersonNode(shirtColor: UIColor) -> SCNNode {
        let person = SCNNode()
        let shirt = makeMaterial(color: shirtColor)
        for x in [Float(-0.22), Float(0.22)] {
            let leg = makeNode(geometry: SCNCapsule(capRadius: 0.16, height: 0.95),
                               material: Palette.pants,
                               position: SCNVector3(x, 0.5, 0))
            person.addChildNode(leg)
        }
        let torso = makeNode(geometry: SCNCapsule(capRadius: 0.42, height: 1.15),
                             material: shirt,
                             position: SCNVector3(0, 1.55, 0))
        torso.scale = SCNVector3(1, 1, 0.78)
        person.addChildNode(torso)
        for x in [Float(-0.55), Float(0.55)] {
            let arm = makeNode(geometry: SCNCapsule(capRadius: 0.14, height: 0.85),
                               material: shirt,
                               position: SCNVector3(x, 1.55, 0))
            person.addChildNode(arm)
        }
        let head = makeNode(geometry: SCNSphere(radius: 0.36),
                            material: Palette.skin,
                            position: SCNVector3(0, 2.45, 0))
        person.addChildNode(head)
        let cap = makeNode(geometry: SCNCylinder(radius: 0.38, height: 0.18),
                           material: Palette.black,
                           position: SCNVector3(0, 2.72, 0))
        person.addChildNode(cap)
        return person
    }

    func buildPolice() {
        let policeColor = makeMaterial(color: UIColor(red: 0.12, green: 0.2, blue: 0.45, alpha: 1),
                                       roughness: 0.4, metalness: 0.25)
        let car = addVehicle(kind: .sedan, name: "دورية", color: policeColor,
                             at: SCNVector3(-24, 0, 58), heading: Float.pi / 2)
        // Light bar.
        let redBar = makeNode(geometry: SCNBox(width: 0.7, height: 0.22, length: 0.5, chamferRadius: 0.05),
                              material: Palette.roofRed,
                              position: SCNVector3(-0.4, 2.18, -0.25))
        car.body.addChildNode(redBar)
        let blueBar = makeNode(geometry: SCNBox(width: 0.7, height: 0.22, length: 0.5, chamferRadius: 0.05),
                               material: Palette.shirt,
                               position: SCNVector3(0.4, 2.18, -0.25))
        car.body.addChildNode(blueBar)
        policeVehicle = car
        policeLightRed = redBar
        policeLightBlue = blueBar
    }

    /// Tall glowing beacon marking the current mission objective.
    func buildMissionBeacon() {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor(red: 1.0, green: 0.75, blue: 0.15, alpha: 0.35)
        material.isDoubleSided = true
        let beacon = SCNNode(geometry: SCNCylinder(radius: 2.2, height: 26))
        beacon.geometry?.materials = [material]
        beacon.position = SCNVector3(0, 13, 0)
        beacon.castsShadow = false
        beacon.isHidden = true
        missionBeacon = beacon
        scene.rootNode.addChildNode(beacon)

        // Shop sign on a village building.
        addSign(at: SCNVector3(-9, 0, 62), yaw: Float.pi / 2, text: "متجر")
        addSign(at: SCNVector3(9, 0, 60), yaw: -Float.pi / 2, text: "بنزين")
    }
}
