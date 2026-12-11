import SceneKit
import UIKit

enum GamePhase {
    case ready
    case playing
    case paused
}

/// One dhab lizard living in the scene. Models face the +Z direction.
final class Dhab {
    let node: SCNNode
    let legs: [SCNNode]
    let tail: SCNNode
    let wanderSpeed: Float
    let fleeSpeed: Float
    let value: Int
    let isGolden: Bool

    var target: SCNVector3
    var wanderTimer: Float = 0
    var isFleeing = false
    var animPhase: Float

    init(node: SCNNode,
         legs: [SCNNode],
         tail: SCNNode,
         wanderSpeed: Float,
         fleeSpeed: Float,
         value: Int,
         isGolden: Bool,
         target: SCNVector3) {
        self.node = node
        self.legs = legs
        self.tail = tail
        self.wanderSpeed = wanderSpeed
        self.fleeSpeed = fleeSpeed
        self.value = value
        self.isGolden = isGolden
        self.target = target
        self.animPhase = Float.random(in: 0...(Float.pi * 2))
    }
}

/// Simple circular obstacle the player cannot walk through.
struct Obstacle {
    let x: Float
    let z: Float
    let radius: Float
}

/// A named area of the open world, shown on the minimap and as a toast.
struct Zone {
    let name: String
    let center: SCNVector3
    let radius: Float
}

/// One dot on the minimap (world coordinates).
struct MapDot: Identifiable {
    let id: Int
    let x: Float
    let z: Float
    let isGolden: Bool
}

extension SCNVector3 {
    var lengthXZ: Float {
        return sqrtf(x * x + z * z)
    }

    func distanceXZ(to other: SCNVector3) -> Float {
        let dx = x - other.x
        let dz = z - other.z
        return sqrtf(dx * dx + dz * dz)
    }

    var normalizedXZ: SCNVector3 {
        let len = lengthXZ
        if len < 0.0001 {
            return SCNVector3(0, 0, 0)
        }
        return SCNVector3(x / len, 0, z / len)
    }
}

func makeMaterial(color: UIColor, roughness: CGFloat = 0.9, metalness: CGFloat = 0.0) -> SCNMaterial {
    let material = SCNMaterial()
    material.lightingModel = .physicallyBased
    material.diffuse.contents = color
    material.roughness.contents = roughness
    material.metalness.contents = metalness
    return material
}

func makeNode(geometry: SCNGeometry,
              material: SCNMaterial,
              position: SCNVector3 = SCNVector3(0, 0, 0)) -> SCNNode {
    // Keep tessellation low so a big open world stays smooth on iPhone.
    if let sphere = geometry as? SCNSphere {
        sphere.segmentCount = 14
    } else if let cylinder = geometry as? SCNCylinder {
        cylinder.radialSegmentCount = 12
        cylinder.heightSegmentCount = 1
    } else if let capsule = geometry as? SCNCapsule {
        capsule.radialSegmentCount = 10
        capsule.heightSegmentCount = 4
    } else if let torus = geometry as? SCNTorus {
        torus.ringSegmentCount = 20
        torus.pipeSegmentCount = 8
    } else if let cone = geometry as? SCNCone {
        cone.radialSegmentCount = 10
        cone.heightSegmentCount = 1
    }
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.position = position
    return node
}

/// Shared materials so the open world does not allocate new ones per node.
enum Palette {
    static let sand = makeMaterial(color: UIColor(red: 0.94, green: 0.78, blue: 0.52, alpha: 1))
    static let sandLight = makeMaterial(color: UIColor(red: 0.97, green: 0.84, blue: 0.6, alpha: 1))
    static let sandDark = makeMaterial(color: UIColor(red: 0.87, green: 0.68, blue: 0.42, alpha: 1))
    static let gravel = makeMaterial(color: UIColor(red: 0.78, green: 0.68, blue: 0.55, alpha: 1))
    static let rock = makeMaterial(color: UIColor(red: 0.56, green: 0.49, blue: 0.43, alpha: 1))
    static let rockDark = makeMaterial(color: UIColor(red: 0.43, green: 0.38, blue: 0.34, alpha: 1))
    static let mountain = makeMaterial(color: UIColor(red: 0.62, green: 0.5, blue: 0.42, alpha: 1))
    static let bush = makeMaterial(color: UIColor(red: 0.42, green: 0.5, blue: 0.27, alpha: 1))
    static let grass = makeMaterial(color: UIColor(red: 0.35, green: 0.58, blue: 0.3, alpha: 1))
    static let trunk = makeMaterial(color: UIColor(red: 0.45, green: 0.33, blue: 0.22, alpha: 1))
    static let palmTrunk = makeMaterial(color: UIColor(red: 0.55, green: 0.42, blue: 0.28, alpha: 1))
    static let canopy = makeMaterial(color: UIColor(red: 0.32, green: 0.52, blue: 0.28, alpha: 1))
    static let palmLeaf = makeMaterial(color: UIColor(red: 0.25, green: 0.6, blue: 0.32, alpha: 1))
    static let water = makeMaterial(color: UIColor(red: 0.2, green: 0.55, blue: 0.75, alpha: 1), roughness: 0.15)
    static let asphalt = makeMaterial(color: UIColor(red: 0.23, green: 0.23, blue: 0.25, alpha: 1), roughness: 0.95)
    static let roadLine = makeMaterial(color: UIColor(red: 0.98, green: 0.9, blue: 0.6, alpha: 1), roughness: 0.8)
    static let wallCream = makeMaterial(color: UIColor(red: 0.96, green: 0.9, blue: 0.78, alpha: 1))
    static let wallWhite = makeMaterial(color: UIColor(red: 0.97, green: 0.96, blue: 0.93, alpha: 1))
    static let wallClay = makeMaterial(color: UIColor(red: 0.82, green: 0.6, blue: 0.42, alpha: 1))
    static let roofRed = makeMaterial(color: UIColor(red: 0.72, green: 0.32, blue: 0.24, alpha: 1))
    static let roofBrown = makeMaterial(color: UIColor(red: 0.5, green: 0.34, blue: 0.22, alpha: 1))
    static let tentCanvas = makeMaterial(color: UIColor(red: 0.88, green: 0.8, blue: 0.64, alpha: 1))
    static let tentStripe = makeMaterial(color: UIColor(red: 0.62, green: 0.25, blue: 0.2, alpha: 1))
    static let windowDark = makeMaterial(color: UIColor(red: 0.15, green: 0.25, blue: 0.35, alpha: 1), roughness: 0.25)
    static let metalPole = makeMaterial(color: UIColor(red: 0.45, green: 0.47, blue: 0.5, alpha: 1),
                                        roughness: 0.4, metalness: 0.6)
    static let lampGlow = makeMaterial(color: UIColor(red: 1.0, green: 0.92, blue: 0.65, alpha: 1), roughness: 0.3)
    static let signGreen = makeMaterial(color: UIColor(red: 0.12, green: 0.45, blue: 0.3, alpha: 1), roughness: 0.6)
    static let burrowDark = makeMaterial(color: UIColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 1))
    static let dhabBody = makeMaterial(color: UIColor(red: 0.78, green: 0.55, blue: 0.28, alpha: 1), roughness: 0.7)
    static let dhabBelly = makeMaterial(color: UIColor(red: 0.92, green: 0.76, blue: 0.5, alpha: 1), roughness: 0.8)
    static let dhabDark = makeMaterial(color: UIColor(red: 0.45, green: 0.32, blue: 0.18, alpha: 1), roughness: 0.8)
    static let dhabStripe = makeMaterial(color: UIColor(red: 0.9, green: 0.45, blue: 0.2, alpha: 1), roughness: 0.7)
    static let golden = makeMaterial(color: UIColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1),
                                     roughness: 0.3, metalness: 0.65)
    static let black = makeMaterial(color: UIColor.black, roughness: 0.4)
    static let skin = makeMaterial(color: UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1), roughness: 0.7)
    static let shirt = makeMaterial(color: UIColor(red: 0.15, green: 0.5, blue: 0.62, alpha: 1), roughness: 0.85)
    static let pants = makeMaterial(color: UIColor(red: 0.32, green: 0.28, blue: 0.2, alpha: 1), roughness: 0.9)
    static let hat = makeMaterial(color: UIColor(red: 0.85, green: 0.66, blue: 0.38, alpha: 1), roughness: 0.9)
    static let wood = makeMaterial(color: UIColor(red: 0.55, green: 0.4, blue: 0.25, alpha: 1), roughness: 0.85)
    static let netRing = makeMaterial(color: UIColor(red: 0.8, green: 0.8, blue: 0.84, alpha: 1),
                                      roughness: 0.3, metalness: 0.7)
    static let markerOrange = makeMaterial(color: UIColor(red: 1.0, green: 0.5, blue: 0.1, alpha: 1), roughness: 0.4)
}

enum VehicleKind {
    case sedan
    case suv
    case pickup
}

/// A drivable (or traffic) car. Model faces +Z.
final class Vehicle {
    let node: SCNNode
    let body: SCNNode
    let wheels: [SCNNode]
    let frontPivots: [SCNNode]
    let kind: VehicleKind
    let name: String
    let topSpeed: Float
    let enginePower: Float
    let grip: Float

    var heading: Float
    var speed: Float = 0
    var velocity = SCNVector3(0, 0, 0)
    var steerAngle: Float = 0
    var wheelSpin: Float = 0
    var isTraffic = false
    var trafficLane: Float = 0
    var trafficDirection: Float = 1

    init(node: SCNNode, body: SCNNode, wheels: [SCNNode], frontPivots: [SCNNode],
         kind: VehicleKind, name: String, heading: Float) {
        self.node = node
        self.body = body
        self.wheels = wheels
        self.frontPivots = frontPivots
        self.kind = kind
        self.name = name
        self.heading = heading
        switch kind {
        case .sedan:
            topSpeed = 42
            enginePower = 15
            grip = 9.5
        case .suv:
            topSpeed = 36
            enginePower = 13
            grip = 8.0
        case .pickup:
            topSpeed = 34
            enginePower = 12
            grip = 7.6
        }
    }
}

/// Fictional wanted character for missions. Model faces +Z.
final class WantedTarget {
    let node: SCNNode
    let name: String
    var target: SCNVector3
    var wanderTimer: Float = 0
    var health = 2
    var animPhase: Float = 0
    var isDown = false

    init(node: SCNNode, name: String, target: SCNVector3) {
        self.node = node
        self.name = name
        self.target = target
    }
}

enum WeaponKind: Int, CaseIterable {
    case net
    case rifle
    case sniper

    var displayName: String {
        switch self {
        case .net: return "شبكة"
        case .rifle: return "بندقية"
        case .sniper: return "قناصة"
        }
    }
}
