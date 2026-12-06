import SwiftUI
import RealityKit
import CraftCore
import CraftRendering

/// 3D render of a `BraidFrame` from `BraidScene`. Each strand is a cord built along the scene's path,
/// and the scene's height makes over/under real geometry instead of drawing order. Like the illustrated
/// canvas this view adds no geometry or order of its own. It is rendered from the recipe; it is not a
/// photograph and not a physical simulation of tension, friction or cord compression.
@available(iOS 18.0, *)
struct BraidModelView: View, Animatable {
    let scene: BraidScene
    let colors: [Strand: CordColor]
    var progress: Double
    @State private var rig = BraidRig()

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        RealityView { content in
            rig.install(in: &content, crossings: scene.recipe.operations.count)
        } update: { _ in
            rig.show(scene.frame(at: progress), colors: colors, crossings: scene.recipe.operations.count)
        }
    }
}

@available(iOS 18.0, *)
@MainActor
private final class BraidRig {
    // Scene units are lane units: lanes sit at x = -1, 0, 1 and each crossing advances one unit along -y.
    static let cordRadius: Float = 0.15
    static let plyDepth: Float = 0.07
    static let plyPitch: Float = 0.16
    static let radialSegments = 24
    static let spacing: Float = 0.02

    private let root = Entity()
    private let camera = PerspectiveCamera()
    private var cords: [Strand: ModelEntity] = [:]
    private var badges: [Strand: Entity] = [:]
    private var materials: [String: PhysicallyBasedMaterial] = [:]
    private var shown: (progress: Double, colors: [Strand: CordColor])?

    func install(in content: inout RealityViewCameraContent, crossings: Int) {
        let table = ModelEntity(mesh: .generatePlane(width: 40, height: 40), materials: [Self.material(
            color: UIColor(red: 0.90, green: 0.86, blue: 0.78, alpha: 1), roughness: 0.95)])
        table.position = [0, -Float(crossings) / 2, -0.55]
        root.addChild(table)

        let anchor = ModelEntity(mesh: .generateBox(width: 2.7, height: 0.28, depth: 0.36, cornerRadius: 0.1),
                                 materials: [Self.material(color: UIColor(Palette.cognac), roughness: 0.55)])
        anchor.position = [0, Float(BraidScene.leadLength), 0]
        root.addChild(anchor)

        for strand in Strand.allCases {
            let cord = ModelEntity()
            cords[strand] = cord
            root.addChild(cord)
            // A disc with the strand's letter, like the illustrated badges, so identity never relies on colour.
            let badge = ModelEntity(mesh: .generatePlane(width: 0.34, height: 0.34, cornerRadius: 0.17),
                                    materials: [Self.material(color: UIColor(Palette.vellum), roughness: 0.9)])
            let letter = ModelEntity(mesh: .generateText(strand.label, extrusionDepth: 0.01,
                                                         font: .systemFont(ofSize: 0.2, weight: .bold)),
                                     materials: [Self.material(color: UIColor(Palette.forest), roughness: 0.6)])
            let bounds = letter.model!.mesh.bounds
            letter.position = [-bounds.center.x, -bounds.center.y, 0.004]
            badge.addChild(letter)
            badges[strand] = badge
            root.addChild(badge)
        }

        let light = DirectionalLight()
        light.light.intensity = 2600
        light.shadow = DirectionalLightComponent.Shadow(maximumDistance: 9, depthBias: 2)
        light.look(at: .zero, from: [-2.5, 2, 6], relativeTo: nil)
        root.addChild(light)

        camera.camera.fieldOfViewInDegrees = 32
        root.addChild(camera)
        content.add(root)
    }

    func show(_ frame: BraidFrame, colors: [Strand: CordColor], crossings: Int) {
        if let shown, shown.progress == frame.progress, shown.colors == colors { return }
        shown = (frame.progress, colors)

        for (order, segment) in frame.segments.filter({ $0.role == .strand }).enumerated() {
            let points = segment.points.map { SIMD3(Float($0.x - 1), Float(-$0.y), Float($0.z)) }
            guard let cord = cords[segment.strand], let badge = badges[segment.strand], let color = colors[segment.strand],
                  let mesh = try? Self.cordMesh(along: points) else { continue }
            cord.model = ModelComponent(mesh: mesh, materials: [material(for: color)])
            // Badges lie on the table past each free end, stacked in the scene's back-to-front order.
            let end = points.last!
            badge.position = [end.x, end.y - 0.32, -0.545 + 0.03 * Float(order)]
        }

        // Follow the working crossing from beyond the free ends, looking back towards the anchor.
        let focus = Float(min(max(frame.progress, 1.2), Double(crossings)))
        let target: SIMD3<Float> = [0, -focus + 0.7, -0.1]
        camera.look(at: target, from: target + [0.35, -4.6, 5.0], upVector: [0, 0, 1], relativeTo: nil)
    }

    private func material(for color: CordColor) -> PhysicallyBasedMaterial {
        if let cached = materials[color.name] { return cached }
        var material = Self.material(color: UIColor(color.base), roughness: 0.72)
        material.sheen = .init(tint: UIColor(white: 0.35, alpha: 1))
        materials[color.name] = material
        return material
    }

    private static func material(color: UIColor, roughness: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: 0)
        return material
    }

    /// A closed-ended tube along `points` whose surface carries three helical plies, like twisted cord.
    /// The twist is measured from the anchored end, so it stays put as the strand grows.
    private static func cordMesh(along path: [SIMD3<Float>]) throws -> MeshResource {
        var centres: [SIMD3<Float>] = [path[0]]
        for (a, b) in zip(path, path.dropFirst()) {
            let pieces = max(1, Int((simd_distance(a, b) / spacing).rounded(.up)))
            centres += (1...pieces).map { a + (b - a) * Float($0) / Float(pieces) }
        }
        let count = centres.count, ring = radialSegments
        let tangents = (0..<count).map { i in simd_normalize(centres[min(i + 1, count - 1)] - centres[max(i - 1, 0)]) }

        var normal = SIMD3<Float>(0, 0, 1)
        var arc: Float = 0
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(count * ring + 2)
        for i in 0..<count {
            if i > 0 { arc += simd_distance(centres[i], centres[i - 1]) }
            let t = tangents[i]
            normal = simd_normalize(normal - simd_dot(normal, t) * t) // parallel transport keeps the plies untwisted by bends
            let binormal = simd_cross(t, normal)
            for j in 0..<ring {
                let theta = Float(j) / Float(ring) * 2 * .pi
                let radius = cordRadius * (1 + plyDepth * cos(3 * theta - 2 * .pi * arc / plyPitch))
                positions.append(centres[i] + radius * (cos(theta) * normal + sin(theta) * binormal))
            }
        }

        var normals: [SIMD3<Float>] = []
        normals.reserveCapacity(positions.count + 2)
        for i in 0..<count {
            for j in 0..<ring {
                let around = positions[i * ring + (j + 1) % ring] - positions[i * ring + (j + ring - 1) % ring]
                let along = positions[min(i + 1, count - 1) * ring + j] - positions[max(i - 1, 0) * ring + j]
                var n = simd_normalize(simd_cross(along, around))
                if simd_dot(n, positions[i * ring + j] - centres[i]) < 0 { n = -n }
                normals.append(n)
            }
        }

        // Wind triangles so their front faces point out of the cord.
        let a0 = positions[0], b0 = positions[1], c0 = positions[ring]
        let outward = simd_dot(simd_cross(b0 - a0, c0 - a0), a0 - centres[0]) > 0
        var indices: [UInt32] = []
        indices.reserveCapacity((count - 1) * ring * 6 + ring * 6)
        func triangle(_ a: Int, _ b: Int, _ c: Int) { indices += outward ? [UInt32(a), UInt32(b), UInt32(c)] : [UInt32(a), UInt32(c), UInt32(b)] }
        for i in 0..<(count - 1) {
            for j in 0..<ring {
                let a = i * ring + j, b = i * ring + (j + 1) % ring, c = a + ring, d = b + ring
                triangle(a, b, c)
                triangle(b, d, c)
            }
        }
        // Caps at both ends.
        for (i, facing) in [(0, -tangents[0]), (count - 1, tangents[count - 1])] {
            let centre = positions.count
            positions.append(centres[i])
            normals.append(facing)
            for j in 0..<ring {
                let a = i * ring + j, b = i * ring + (j + 1) % ring
                let ccw = simd_dot(simd_cross(positions[b] - positions[a], centres[i] - positions[a]), facing) > 0
                indices += ccw ? [UInt32(a), UInt32(b), UInt32(centre)] : [UInt32(a), UInt32(centre), UInt32(b)]
            }
        }

        var descriptor = MeshDescriptor(name: "cord")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.primitives = .triangles(indices)
        return try MeshResource.generate(from: [descriptor])
    }
}
