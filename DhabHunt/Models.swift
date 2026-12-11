import SceneKit
import UIKit

enum GamePhase {
    case ready
    case playing
    case paused
    case gameOver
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
    geometry.materials = [material]
    let node = SCNNode(geometry: geometry)
    node.position = position
    return node
}

/// Shared materials so spawning many dhabs does not allocate new ones.
enum Palette {
    static let sand = makeMaterial(color: UIColor(red: 0.93, green: 0.76, blue: 0.49, alpha: 1))
    static let sandDark = makeMaterial(color: UIColor(red: 0.85, green: 0.65, blue: 0.38, alpha: 1))
    static let rock = makeMaterial(color: UIColor(red: 0.55, green: 0.48, blue: 0.42, alpha: 1))
    static let rockDark = makeMaterial(color: UIColor(red: 0.42, green: 0.37, blue: 0.33, alpha: 1))
    static let bush = makeMaterial(color: UIColor(red: 0.45, green: 0.48, blue: 0.28, alpha: 1))
    static let trunk = makeMaterial(color: UIColor(red: 0.45, green: 0.33, blue: 0.22, alpha: 1))
    static let canopy = makeMaterial(color: UIColor(red: 0.35, green: 0.5, blue: 0.3, alpha: 1))
    static let burrowDark = makeMaterial(color: UIColor(red: 0.08, green: 0.05, blue: 0.03, alpha: 1))
    static let dhabBody = makeMaterial(color: UIColor(red: 0.72, green: 0.58, blue: 0.36, alpha: 1), roughness: 0.75)
    static let dhabBelly = makeMaterial(color: UIColor(red: 0.85, green: 0.72, blue: 0.5, alpha: 1), roughness: 0.8)
    static let dhabDark = makeMaterial(color: UIColor(red: 0.5, green: 0.4, blue: 0.25, alpha: 1), roughness: 0.8)
    static let golden = makeMaterial(color: UIColor(red: 1.0, green: 0.78, blue: 0.25, alpha: 1),
                                     roughness: 0.3, metalness: 0.65)
    static let black = makeMaterial(color: UIColor.black, roughness: 0.4)
    static let skin = makeMaterial(color: UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1), roughness: 0.7)
    static let shirt = makeMaterial(color: UIColor(red: 0.2, green: 0.45, blue: 0.55, alpha: 1), roughness: 0.85)
    static let pants = makeMaterial(color: UIColor(red: 0.35, green: 0.3, blue: 0.22, alpha: 1), roughness: 0.9)
    static let hat = makeMaterial(color: UIColor(red: 0.8, green: 0.62, blue: 0.35, alpha: 1), roughness: 0.9)
    static let wood = makeMaterial(color: UIColor(red: 0.55, green: 0.4, blue: 0.25, alpha: 1), roughness: 0.85)
    static let netRing = makeMaterial(color: UIColor(red: 0.75, green: 0.75, blue: 0.78, alpha: 1),
                                      roughness: 0.35, metalness: 0.7)
}
