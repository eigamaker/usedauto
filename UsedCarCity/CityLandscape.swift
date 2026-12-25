import SceneKit
import simd

/// Small scenery is baked into spatial batches. Vertex colours let leaves,
/// stone, wood and highlights share one lit material per batch.
@MainActor
final class CityLandscape {
    typealias V = SIMD3<Float>
    private struct Vertex {
        var position: V
        var normal: V
        var color: SIMD4<Float>
    }

    private var vertices: [Vertex] = []
    private var indices: [UInt32] = []
    private static let up = V(0, 1, 0)
    private static let ring = (3...16).map { count in
        (0..<count).map { i in
            let angle = 2 * Float.pi * Float(i) / Float(count)
            return V(cos(angle), 0, sin(angle))
        }
    }

    private static let tileSize = 24

    static func tile(for cell: GridCoordinate) -> GridCoordinate {
        GridCoordinate(column: cell.column / tileSize, row: cell.row / tileSize)
    }

    static func forEachTile(rows: Range<Int>, columns: Range<Int>, build: (Range<Int>, Range<Int>) -> Void) {
        for row in stride(from: rows.lowerBound, to: rows.upperBound, by: tileSize) {
            for column in stride(from: columns.lowerBound, to: columns.upperBound, by: tileSize) {
                build(row..<min(row + tileSize, rows.upperBound), column..<min(column + tileSize, columns.upperBound))
            }
        }
    }

    nonisolated static func seed(_ x: Int, _ z: Int, _ salt: Int) -> Float {
        var v = UInt64(bitPattern: Int64(x &* 73_856_093 ^ z &* 19_349_663 ^ salt &* 83_492_791))
        v = (v ^ (v >> 33)) &* 0xff51_afd7_ed55_8ccd
        v = (v ^ (v >> 33)) &* 0xc4ce_b9fe_1a85_ec53
        return Float((v ^ (v >> 33)) % 10000) / 10000
    }

    private static func tint(_ rgb: Int) -> V {
        let c = V(Float(rgb >> 16), Float((rgb >> 8) & 255), Float(rgb & 255)) / 255
        return c * c
    }

    func attach(to parent: SCNNode, name: String, shadow: Bool = true) {
        guard !indices.isEmpty else { return }
        let data = vertices.withUnsafeBytes { Data($0) }
        func source(_ semantic: SCNGeometrySource.Semantic, _ offset: Int, _ components: Int) -> SCNGeometrySource {
            SCNGeometrySource(
                data: data, semantic: semantic, vectorCount: vertices.count,
                usesFloatComponents: true, componentsPerVector: components,
                bytesPerComponent: MemoryLayout<Float>.size, dataOffset: offset,
                dataStride: MemoryLayout<Vertex>.stride)
        }
        let mesh = SCNGeometry(
            sources: [
                source(.vertex, 0, 3),
                source(.normal, MemoryLayout<Vertex>.offset(of: \.normal)!, 3),
                source(.color, MemoryLayout<Vertex>.offset(of: \.color)!, 4),
            ], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let surface = SCNMaterial()
        surface.lightingModel = .lambert
        surface.diffuse.contents = UIColor.white
        mesh.firstMaterial = surface
        let node = SCNNode(geometry: mesh)
        node.castsShadow = shadow
        node.name = name
        parent.addChildNode(node)
        vertices.removeAll(keepingCapacity: true)
        indices.removeAll(keepingCapacity: true)
    }

    private func vertex(_ p: V, _ n: V, _ color: V) {
        vertices.append(Vertex(position: p, normal: n, color: SIMD4(color, 1)))
    }

    private func strip(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) {
        indices.append(a)
        indices.append(b)
        indices.append(c)
        indices.append(a)
        indices.append(c)
        indices.append(d)
    }

    func face(_ a: V, _ b: V, _ c: V, _ d: V, _ color: Int) {
        let n = simd_normalize(simd_cross(b - a, c - a))
        let start = UInt32(vertices.count)
        let tint = Self.tint(color)
        vertex(a, n, tint)
        vertex(b, n, tint)
        vertex(c, n, tint)
        vertex(d, n, tint)
        strip(start, start + 1, start + 2, start + 3)
    }

    func box(_ p: V, _ size: V, _ color: Int) {
        let x = V(size.x / 2, 0, 0)
        let y = V(0, size.y / 2, 0)
        let z = V(0, 0, size.z / 2)
        let a = p - x - z
        let b = p + x - z
        let c = p + x + z
        let d = p - x + z
        face(a + y, d + y, c + y, b + y, color)
        face(a - y, b - y, c - y, d - y, color)
        face(d - y, c - y, c + y, d + y, color)
        face(b - y, a - y, a + y, b + y, color)
        face(a - y, d - y, d + y, a + y, color)
        face(c - y, b - y, b + y, c + y, color)
    }

    /// Tapered round branch, light standard or steel cable between two points.
    func rod(_ a: V, _ b: V, _ radius: Float, _ tip: Float, _ color: Int, sides: Int = 6) {
        let axis = simd_normalize(b - a)
        let u = simd_normalize(simd_cross(axis, abs(axis.y) > 0.96 ? V(0, 0, 1) : Self.up))
        let v = simd_cross(u, axis)
        let start = UInt32(vertices.count)
        let tint = Self.tint(color)
        for (i, r) in Self.ring[sides - 3].enumerated() {
            let n = u * r.x + v * r.z
            vertex(a + n * radius, n, tint * 0.8)
            vertex(b + n * tip, n, tint)
            let j = start + UInt32(i * 2)
            let k = start + UInt32((i + 1) % sides * 2)
            strip(j, j + 1, k + 1, k)
            if i > 0 && i < sides - 1 {
                indices.append(contentsOf: [start + 1, k + 1, j + 1, start, j, k])
            }
        }
    }

    private struct CrownPoint {
        let lower: V, upper: V
        let lowerNormal: V, upperNormal: V
        let shade: Float, light: Float
    }

    private static let pineProfiles = crownProfiles(pine: true)
    private static let leafProfiles = crownProfiles(pine: false)

    private static func crownProfiles(pine: Bool) -> [[CrownPoint]] {
        ring.map { circle in
            circle.enumerated().map { i, r in
                let t = Float((i * 5 + 2) % 7) / 7 - 0.5
                let lower = r * (1 + 0.16 * t) + V(0, (pine ? -0.62 : -0.18) + t * 0.31, 0)
                let upper = r * (pine ? 0.49 : 0.78) + V(0, (pine ? 0.26 : 0.59) - t * 0.2, 0)
                return CrownPoint(lower: lower, upper: upper,
                                  lowerNormal: simd_normalize(r + V(0, pine ? 0.36 : -0.15, 0)),
                                  upperNormal: simd_normalize(r + V(0, 0.74, 0)),
                                  shade: 0.76 + t * 0.16, light: 1.04 - t * 0.15)
            }
        }
    }

    /// Sculpt a crown with an irregular equator, rounded shoulders and a
    /// darker underside. The pine profile has a flared, scalloped skirt.
    func crown(_ p: V, _ size: V, _ color: Int, sides: Int = 7, pine: Bool = false) {
        let base = UInt32(vertices.count)
        let tint = Self.tint(color)
        let profile = (pine ? Self.pineProfiles : Self.leafProfiles)[sides - 3]
        vertex(p - Self.up * size.y, -Self.up, tint * 0.42)
        vertex(p + Self.up * size.y, Self.up, tint * 1.17)
        for (i, point) in profile.enumerated() {
            vertex(p + point.lower * size, point.lowerNormal, tint * point.shade)
            vertex(p + point.upper * size, point.upperNormal, tint * point.light)
            let j = base + 2 + UInt32(2 * i)
            let k = base + 2 + UInt32(2 * ((i + 1) % sides))
            strip(j, j + 1, k + 1, k)
            indices.append(contentsOf: [base, j, k, base + 1, k + 1, j + 1])
        }
    }

    func tree(_ p: V, scale s: Float, seed: Int, pine: Bool = false, distant: Bool = false) {
        let phase = Float(seed % 37) * 0.59
        func at(_ x: Float, _ y: Float, _ z: Float) -> V { p + V(x, y, z) * s }
        rod(p, at(0.15, 4.5, 0), 0.51 * s, 0.25 * s, 0x825238, sides: distant ? 4 : 7)
        if pine {
            let shades =
                seed.isMultiple(of: 2)
                ? [0x206648, 0x2b8053, 0x409660, 0x68b05e]
                : [0x246754, 0x348b69, 0x51a778, 0x7fbd73]
            for i in 0..<(distant ? 3 : 4) {
                let radius = 2.96 - Float(i) * (distant ? 0.69 : 0.58)
                let height = 3.3 + Float(i) * (distant ? 2.1 : 1.62)
                crown(at(0.1, height, 0), V(radius, 2.42, radius) * s, shades[i], sides: distant ? 6 : 10, pine: true)
                if !distant && i < 3 {
                    for j in 0..<5 {
                        let angle = phase + Float(j) * 1.2566 + Float(i) * 0.68
                        let offset = radius * 0.75
                        let tip = at(cos(angle) * offset, height - 0.55, sin(angle) * offset)
                        crown(tip, V(radius * 0.46, 1.36, radius * 0.46) * s, shades[i + 1], sides: 5, pine: true)
                    }
                }
            }
            return
        }
        let palette = [
            [0x397b47, 0x58a644, 0x85bf46, 0xb6d959],
            [0x287659, 0x389354, 0x62b957, 0x98d96a],
            [0x3e8036, 0x75ac38, 0xa4c943, 0xcadb59],
            [0x216854, 0x318e68, 0x49aa69, 0x82c668],
            [0xa04056, 0xe36b78, 0xff9694, 0xffc6ab],
        ]
        let colors = palette[seed.isMultiple(of: 17) ? 4 : abs(seed) % 4]
        if distant {
            crown(at(0, 4.6, 0), V(3.5, 2.65, 3.45) * s, colors[1], sides: 6)
            crown(at(0.63, 6.5, 0.32), V(2.63, 2.1, 2.7) * s, colors[2], sides: 6)
            return
        }
        for i in 0..<5 {
            let angle = phase + Float(i) * 1.25664
            let x = cos(angle)
            let z = sin(angle)
            let height = 4.35 + Float((seed + i * 7) % 5) * 0.34
            let tip = at(x * 2.15, height, z * 2.15)
            rod(at(0, 1.52 + Float(i) * 0.29, 0), tip, 0.26 * s, 0.11 * s, 0x98623b)
            crown(tip, V(1.93, 1.86, 1.96) * s, colors[i % 2 == 0 ? 1 : 0])
            crown(tip + V(x * 0.22, 1.04, z * 0.29) * s, V(1.52, 1.27, 1.58) * s, colors[2])
            crown(tip + V(x * 1.53, 0.52, z * 1.52) * s, V(0.71, 0.69, 0.73) * s, colors[1], sides: 5)
        }
        crown(at(0, 6.52, 0), V(2.87, 2.32, 2.6) * s, colors[2], sides: 9)
        for i in 0..<3 {
            let a = phase + Float(i) * 2.094
            crown(
                at(cos(a) * 1.28, 7.65 + Float(i) * 0.24, sin(a) * 1.28),
                V(1.44, 1.13, 1.37) * s, colors[3])
        }
    }

    func flowerBed(_ p: V, scale: Float, seed: Int) {
        for i in 0..<4 {
            let a = Float(seed % 11 + i) * 2.4
            let offset = V(cos(a) * 1.42, 0.78, sin(a) * 1.2) * scale
            crown(p + offset, V(1.55, 1.15, 1.32) * scale, i % 2 == 0 ? 0x52983d : 0x77b443, sides: 6)
            let flower = [0xffbc23, 0xff774f, 0xfff0bd][abs(seed) % 3]
            crown(p + offset * 1.36 + Self.up * (0.78 * scale), V(0.48, 0.37, 0.48) * scale, flower, sides: 5)
        }
    }
}

extension CityLandscape {
    /// Local coordinates along the street, up and out toward the verge.
    func lamp(_ foot: V, inward: V) {
        let metal = 0x314657
        let h = Self.up
        rod(foot, foot + h * 1.9, 0.54, 0.36, metal, sides: 8)
        rod(foot + h, foot + h * 10, 0.29, 0.19, metal)
        rod(foot + h * 1.5, foot + h * 1.85, 0.43, 0.43, 0xf5ae41)
        let elbow = foot + h * 11 + inward * 1.2
        rod(foot + h * 9.75, elbow, 0.24, 0.2, metal)
        rod(elbow, elbow + inward * 2.2, 0.21, 0.21, metal)
        let lens = elbow + inward * 2.25
        let shape = V(0.81, 0.5, 0.81) + inward * inward * 0.77
        crown(lens, shape, metal)
        crown(lens - h * 0.22, shape * 0.86, 0xffedac)
    }

    func signal(_ foot: V, inward: V, travel: V) {
        let up = Self.up
        let head = foot + up * 8.9 + inward * 3.3
        let metal = 0x344a5a
        rod(foot, foot + up * 9.9, 0.32, 0.21, metal)
        rod(foot, foot + up * 1.4, 0.56, 0.48, 0x687887)
        rod(foot + up * 9.4, head + up * 0.5, 0.22, 0.22, metal)
        box(head, inward * inward * 4.3 + V(1, 2.1, 1), 0x213340)
        for i in -1...1 {
            let center = head + inward * (1.55 * Float(i)) - travel * 0.48
            rod(center, center - travel * 0.37, 0.72, 0.67, metal, sides: 8)
            let colors = travel.x == 0 ? [0x177060, 0x985526, 0xff4932] : [0x39f8a4, 0x985526, 0x9b3930]
            crown(center - travel * 0.4, V(repeating: 0.55), colors[i + 1])
        }
    }

    func drain(_ p: V, along: V) {
        let length = along * along
        box(p, V(0.85, 0.05, 0.85) + length * 1.45, 0x334451)
        for i in -2...2 {
            box(p + along * Float(i) * 0.41 + Self.up * 0.038, V(0.8, 0.045, 0.8) - length * 0.66, 0x819092)
        }
    }

    func arrow(_ p: V, travel: V) {
        let right = simd_cross(travel, Self.up)
        let white = 0xfff5d8
        box(p, travel * travel * 3.7 + V(0.48, 0.025, 0.48), white)
        let tip = p + travel * 3.5
        face(tip + right * 0.05, tip - right * 0.05, p + travel - right * 1.44, p + travel + right * 1.44, white)
    }
}

/// The Suihama backdrop continues the grassy land beyond the playable grid.
/// The river mouth, coastal strip and rail-free road exits stay at grade.
extension CityLandscape {
    private static let trailRuns = [-870 ... -170, 210...630]

    static func trailEntrance(at x: Float) -> Bool {
        trailRuns.contains { abs(x - Float($0.lowerBound)) < 10 || abs(x - Float($0.upperBound)) < 10 }
    }

    private func relief(_ x: Float, _ z: Float, bounds: GridWorldBounds) -> Float {
        let border = max(bounds.minX - x, bounds.minZ - z, z - bounds.maxZ) - 65
        let coast: Float = z < 0 ? 706 : 306
        let river = z < bounds.minZ ? abs(x + 20) - 23 : 1000
        let distance = min(border, coast - x, river)
        if distance <= 0 { return -1 }
        let swell = sin(x * 0.0042 + cos(z * 0.004)) * cos(z * 0.0054)
        let ridge = sin((x + z) * 0.0064) * cos((x - z) * 0.0033)
        let rough = sin(x * 0.027 + cos(z * 0.022)) * sin(z * 0.021)
        let height = 0.57 + 0.27 * swell + 0.18 * ridge + 0.024 * rough
        let gain = z > bounds.maxZ ? min(115, border * 0.32) : min(650, border * 0.38)
        return min(gain, distance * 0.85) * height - 0.35
    }

    func buildOutskirts(of map: GridCityMap, in root: SCNNode) {
        let bounds = map.metrics.worldBounds(of: map.size)
        let step: Float = 40
        func elevation(_ x: Float, _ z: Float) -> Float { relief(x, z, bounds: bounds) }
        // Adjacent hillside quads use identical heights, normals and tints
        // at each shared corner. Compute that vertex once and reuse its index.
        let rows = -124...89
        let columns = -124...17
        let gridWidth = columns.count + 1
        var corners = Array(repeating: UInt32.max, count: (rows.count + 1) * gridWidth)
        func corner(_ col: Int, _ row: Int) -> UInt32 {
            let offset = (row - rows.lowerBound) * gridWidth + col - columns.lowerBound
            if corners[offset] != .max { return corners[offset] }
            let index = UInt32(vertices.count)
            let u = Float(col) * step, v = Float(row) * step
            let h = elevation(u, v)
            let normal = simd_normalize(
                V(
                    elevation(u - 18, v) - elevation(u + 18, v), 36,
                    elevation(u, v - 18) - elevation(u, v + 18)))
            let far = min(1, max(0, (-u - v - 2100) / 3200))
            let slope = min(1, max(0, (1 - normal.y) * 3.8))
            let meadow = Self.tint(0x76ae51) * (1 - slope) + Self.tint(0x388457) * slope
            let mist = Self.tint(0x79adb2) + V(repeating: max(0, h - 395) * 0.00068)
            vertex(V(u, h, v), normal, meadow * (1 - far) + mist * far)
            corners[offset] = index
            return index
        }
        for row in rows {
            for col in columns {
                let x = Float(col) * step
                let z = Float(row) * step
                if x >= bounds.minX && z >= bounds.minZ && z < bounds.maxZ { continue }
                strip(corner(col, row), corner(col, row + 1),
                      corner(col + 1, row + 1), corner(col + 1, row))
            }
        }
        attach(to: root, name: "coastal-hills", shadow: false)

        // Low split rails and a winding footpath connect the ends of the
        // residential streets. Its entire width fits on the level forest verge.
        func trailZ(_ x: Float) -> Float {
            bounds.minZ - 18 + 9 * sin(x * 0.023) + 6 * cos(x * 0.045)
        }
        for run in Self.trailRuns {
            // Finish the trail at the sidewalk of the outermost local road.
            for end in [run.lowerBound, run.upperBound] {
                let direction: Float = end == run.lowerBound ? 1 : -1
                let x = Float(end)
                let start = trailZ(x)
                let finish = bounds.minZ + 41
                let inset = V(3.25, 0, 0)
                let a = V(x, 0.40, start)
                let b = V(x, 0.40, finish)
                face(a - inset, b - inset, b + inset, a + inset, 0xd6b671)
                rod(a - Self.up * 0.13, a + Self.up * 0.06, 7.2, 7.2, 0xd6b671, sides: 12)
                lamp(a + V(-5.3 * direction, 0, 0), inward: V(direction, 0, 0))
                for sign: Float in [-1, 1] {
                    let p = V(x + sign * 7.5, 0.32, finish - 7)
                    flowerBed(p, scale: 1.3, seed: abs(end))
                    tree(p, scale: 1.57, seed: abs(end + Int(sign)))
                }
            }
            for x in stride(from: run.lowerBound, to: run.upperBound, by: 5) {
                let a = V(Float(x), 0.37, trailZ(Float(x)))
                let b = V(Float(x + 5), 0.37, trailZ(Float(x + 5)))
                let w = V(0, 0, 3.3)
                face(a - w, a + w, b + w, b - w, 0xd6b671)
                if x % 100 == 0 || x % 100 == 5 || x % 100 == -5 {
                    let post = a - w * 1.6
                    rod(post, post + Self.up * 3.4, 0.45, 0.42, 0x885231)
                    rod(post + Self.up * 2.5, b - w * 1.6 + Self.up * 2.5, 0.36, 0.36, 0xa5683c)
                    rod(b - w * 1.6, b - w * 1.6 + Self.up * 3.4, 0.45, 0.42, 0x885231)
                }
                if x % 35 == 0 { flowerBed(a + w * 2.4, scale: 1.41, seed: abs(x)) }
            }
        }
        attach(to: root, name: "woodland-trail")
        // The forest follows patches of dense growth separated by clearings.
        CityLandscape.forEachTile(rows: -85..<79, columns: -85..<25) { rows, columns in
            // The position jitter is positive and always less than one cell.
            // Interior tiles cannot pass the edge check below.
            if Float(columns.lowerBound) * 27 >= bounds.minX,
               Float(rows.lowerBound) * 27 >= bounds.minZ,
               Float(rows.upperBound) * 27 <= bounds.maxZ { return }
            for row in rows {
                for col in columns {
                    let x = (Float(col) + Self.seed(col, row, 1) * 0.83) * 27
                    let z = (Float(row) + Self.seed(col, row, 2) * 0.83) * 27
                    let edge = max(bounds.minX - x, bounds.minZ - z, z - bounds.maxZ)
                    guard edge > 9, x < (z < 0 ? 694 : 298), z > bounds.minZ || abs(x + 20) > 40 else { continue }
                    let trail = trailZ(x)
                    if abs(z - trail) < 9 { continue }
                    if z >= trail - 10 && Self.trailEntrance(at: x) { continue }
                    let coverage = sin(x * 0.019 + sin(z * 0.013)) + cos(z * 0.027 + x * 0.011)
                    let chance = 0.40 + coverage * 0.29 - max(0, edge - 510) * 0.00065
                    guard Self.seed(col, row, 3) < chance else { continue }
                    let p = V(x, max(0.28, elevation(x, z)), z)
                    let s = 2.1 + Self.seed(col, row, 5) * 2.3 + min(2.6, edge * 0.005)
                    let seed = abs(col * 1327 + row * 877)
                    if seed % 13 == 0 {
                        crown(p, V(3.9, 2.5, 3.1) * s, 0x929486)
                        crown(p + V(2.8, 0, 0.67) * s, V(2, 1.26, 2) * s, 0xbaba9f)
                    } else {
                        let rooted = p - Self.up * min(p.y, max(0, s - 2) * 1.9)
                        tree(rooted, scale: s, seed: seed + 1, pine: seed % 5 < 3, distant: edge > 150)
                        if edge < 140 {
                            flowerBed(p + V(3.6, 0, 2.1), scale: 1.6, seed: seed)
                            crown(p + V(-3, 1.5, -2), V(4.5, 3.8, 4.1), 0x59983b)
                        }
                    }
                }
            }
            attach(to: root, name: "wooded-slopes")
        }

        for (i, x) in [Float(-1590), -1390, -1170, -980].enumerated() {
            let z = -1490 + Float(i) * 58
            let foot = V(x, elevation(x, z) - 8, z)
            let hub = foot + V(0, 130, 0)
            rod(foot, hub, 7, 3.4, 0xf6f3dd, sides: 10)
            crown(hub, V(9, 8, 8), 0xf9f6df)
            for blade in 0..<3 {
                let a = Float(i) * 0.62 + Float(blade) * 2.0944
                let dir = V(cos(a) * 0.707, sin(a), -cos(a) * 0.707)
                rod(hub + dir * 4, hub + dir * 24, 2.5, 5, 0xffffff)
                rod(hub + dir * 24, hub + dir * 79, 5, 0.8, 0xfff5dc)
                rod(hub + dir * 74, hub + dir * 80, 1.5, 0.8, 0xeb6143)
            }
        }
        attach(to: root, name: "ridge-wind-farm")
    }
}

extension CityLandscape {
    /// Sand, granite and turf follow the same irregular coastline around a knoll.
    private func island(_ p: V, _ radii: V, seed: Int, forest: Bool = true) {
        let count = 32
        let bands: [(Float, Float, Int)] = [
            (1.0, -0.02, 0xe6ffff), (0.986, 0.66, 0xfff3bb), (0.91, 1.8, 0xe8bf79),
            (0.86, 2.6, 0x938573), (0.79, 0.42 * radii.y, 0xb4af8d),
            (0.76, 0.49 * radii.y, 0x639643), (0.52, 0.80 * radii.y, 0x85bb4a),
            (0.29, radii.y, 0x87c659), (0, radii.y, 0xa0c85b),
        ]
        let start = UInt32(vertices.count)
        for (layer, band) in bands.enumerated() {
            for i in 0..<count {
                let a = Float(i) * 2 * Float.pi / Float(count)
                let r = 1 + sin(a * 3 + Float(seed)) * 0.085 + cos(a * 7) * 0.058 + Self.seed(i, seed, 1) * 0.065
                let radial = V(cos(a), 0, sin(a))
                var point = p + radial * radii * (band.0 * r)
                point.y = band.1
                let normal = simd_normalize(Self.up + radial * (layer == 3 || layer == 4 ? 2.4 : band.0 * 0.5))
                vertex(point, normal, Self.tint(band.2))
                if layer > 0 {
                    let j = start + UInt32(layer * count + i)
                    let k = start + UInt32(layer * count + (i + 1) % count)
                    strip(j - UInt32(count), j, k, k - UInt32(count))
                }
            }
        }
        for i in 0..<18 {
            let a = Float(i) * 2.4
            let r = Self.seed(i, seed, 2)
            let along = V(cos(a), 0, sin(a)) * radii
            let rock = p + along * (0.89 + 0.22 * r)
            crown(rock, V(0.088, 0.16, 0.054) * radii, 0x968e80)
            if forest {
                let t = p + along * (0.34 + 0.38 * r) + Self.up * radii.y * (0.86 - r * 0.5)
                tree(
                    t, scale: min(5, radii.x * 0.043) * (0.67 + 0.43 * r), seed: i * 127 + seed, pine: i % 3 != 0,
                    distant: true)
            }
        }
    }

    private func beacon(_ p: V) {
        let ivory = 0xfff6de
        let red = 0xec5636
        let iron = 0x31465b
        func drum(_ bottom: Float, _ top: Float, _ r: Float, _ end: Float, _ color: Int) {
            rod(p + Self.up * bottom, p + Self.up * top, r, end, color, sides: 16)
        }
        drum(-2, 5, 24, 24, iron)
        drum(5, 31, 18, 15, ivory)
        drum(31, 53, 15, 12, red)
        drum(53, 74, 12, 10, ivory)
        drum(74, 79, 17, 17, iron)
        drum(79, 96, 10, 10, 0xffcd54)
        drum(96, 99, 14, 14, red)
        drum(99, 110, 14, 1.4, red)
        drum(110, 117, 1.2, 0.8, iron)
        for i in 0..<8 {
            let a = Float(i) * Float.pi / 4
            let radial = V(cos(a), 0, sin(a))
            rod(p + radial * 10 + Self.up * 79, p + radial * 10 + Self.up * 97, 0.84, 0.84, iron)
        }
        for h: Float in [17, 41, 62] {
            box(p + V(0, h, 19 - h * 0.13), V(4.8, 7, 2), iron)
        }
    }

    private func sailboat(_ p: V, _ s: Float, _ accent: Int) {
        func pt(_ x: Float, _ y: Float, _ z: Float = 0) -> V { p + V(x, y, z) * s }
        crown(p, V(23, 3.4, 7) * s, 0xcaf7ee, sides: 10)
        crown(pt(0, 2), V(20, 4.3, 6) * s, accent, sides: 10)
        crown(pt(-1, 4.1), V(20, 3, 6.25) * s, 0xfff8da, sides: 10)
        rod(pt(0, 4), pt(0, 39), 0.63 * s, 0.37 * s, 0x4f5148)
        func sail(_ a: V, _ b: V, _ c: V, _ d: V, _ color: Int) {
            face(a, b, c, d, color)
            face(d, c, b, a, color)
        }
        sail(pt(-17, 9), pt(-1, 10), pt(-1, 35), pt(-4, 31, 1), 0xfff9e3)
        sail(pt(1, 10), pt(16, 10), pt(3, 29, 2), pt(1, 32), accent)
        sail(pt(-8, 36), pt(0, 34), pt(0, 39), pt(-6, 38), accent)
    }

    func bay(in parent: SCNNode) {
        // Keep the bridge deck clear all the way to the far tunnel portal.
        island(V(1320, 0, 760), V(357, 138, 290), seed: 11, forest: false)
        let entry = V(979, 0, 780)
        box(entry + V(0, 22, 0), V(42, 45, 78), 0xad9e85)
        box(entry + V(-22, 15, 0), V(3, 30, 47), 0x233649)
        box(entry + V(0, 45, 0), V(50, 5, 86), 0xefe5ca)
        for side: Float in [-1, 1] {
            for i in 0..<12 {
                let base = V(1040 + Float(i) * 24, 85, 780 + side * (65 + Float(i % 4) * 21))
                tree(base, scale: 5.5, seed: i * 37 + 32, pine: i % 3 != 0, distant: true)
                crown(base - V(0, 30, 0), V(63, 54, 68), 0x669639)
            }
        }
        for i in 0..<143 {
            let a = Float(i) * 2.4
            let r = Self.seed(i, 12, 5) * 0.74
            let x = Float(1320) + cos(a) * r * 357
            let z = Float(760) + sin(a) * r * 290
            let h = 136 - max(0, r - 0.29) * 157
            let size = 3.2 + Self.seed(i, 100, 6) * 3.8
            tree(V(x, h - 5, z), scale: size, seed: i * 7 + 11, pine: i % 3 != 1, distant: true)
        }
        island(V(938, 0, 126), V(128, 42, 95), seed: 7)
        beacon(V(938, 42, 126))
        island(V(1045, 0, 6), V(48, 16, 46), seed: 17)
        island(V(1535, 0, 1610), V(214, 80, 129), seed: 34)
        island(V(1680, 0, 1740), V(74, 30, 60), seed: 33)
        for i in 0..<7 {
            let z = Float(i) * 310 + 1180
            island(V(272, 0, z), V(115 + Float(i % 3) * 58, 44, 206), seed: i * 29)
        }
        for (i, position) in [
            V(660, 0, 352), V(821, 0, 441), V(1190, 0, 260), V(640, 0, 1130),
            V(785, 0, 1290), V(1410, 0, 1970), V(1120, 0, 1730), V(1020, 0, -415),
            V(621, 0, -66), V(1160, 0, 2300), V(520, 0, 546),
        ].enumerated() {
            sailboat(position, i % 2 == 0 ? 1.42 : 1.08, [0xff6840, 0xffb124, 0x1878ba][i % 3])
        }
        attach(to: parent, name: "bay-islands")
    }

    func cableBridge(in parent: SCNNode) {
        let ivory = 0xfff6d7
        for x: Float in [488, 764] {
            for side: Float in [-1, 1] {
                let pier = V(x, 0, 780 + side * 23)
                let top = V(x, 100, 780 + side * 13)
                rod(pier, top, 5, 3.6, ivory, sides: 8)
                rod(pier, pier + Self.up * 12, 8, 7.5, 0x2a6772, sides: 8)
                rod(top, top + Self.up * 4, 3.7, 3.7, 0xff6c30)
                for s: Float in [-1, 1] {
                    for i in 1...6 {
                        let base = pier + V(s * Float(18 * i + 15), 2.75, -side * 3.4)
                        box(base - Self.up * 1.2, V(3.4, 3.4, 2.3), 0x286577)
                        box(base + Self.up * 0.6, V(3.6, 0.58, 2.5), ivory)
                        rod(base, top - Self.up * Float(6 - i) * 7.6, 0.79, 0.71, 0xf7eabe)
                    }
                }
            }
            box(V(x, 90, 780), V(7, 8, 29), ivory)
            box(V(x, 52, 780), V(6, 5, 35), ivory)
        }
        attach(to: parent, name: "bay-cable-bridge")
    }
}

extension CityLandscape {
    /// Turquoise shallows follow the five steps of Suihama's bay, with a
    /// second shelf around the rocks. Keep the animated ripples on top.
    static let shallows = """
        #pragma body
        float2 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xz;
        float shore = length(max(float2(p.x-720., p.y+600.), float2(0)));
        shore = min(shore, length(max(float2(p.x-600., p.y+200.), float2(0))));
        shore = min(shore, length(max(float2(p.x-440., p.y-200.), float2(0))));
        shore = min(shore, length(max(float2(p.x-360., p.y-600.), float2(0))));
        shore = min(shore, max(0., p.x-320.));
        shore = min(shore, length((p-float2(938.,126.))*float2(1.,1.35))-120.);
        shore = min(shore, length((p-float2(1320.,760.))*float2(1.,1.23))-352.);
        shore = min(shore, length((p-float2(1535.,1610.))*float2(1.,1.61))-214.);
        float ripple = 5.0*sin(dot(p,float2(.08,.031))) + 6.0*cos(p.y*.05);
        float depth = smoothstep(0.,120.,shore+ripple);
        float deep = smoothstep(100.,730.,shore);
        _surface.diffuse.rgb *= mix(float3(1.82,1.62,0.93),float3(1.),depth) * (1.0-deep*0.28);
        """

    private func umbrella(_ p: V, _ accent: Int) {
        rod(p, p + Self.up * 8, 0.21, 0.18, 0xbf8053)
        let ring = Self.ring[9]
        for i in 0..<12 {
            let a = ring[i]
            let b = ring[(i + 1) % 12]
            let top = p + Self.up * 8.5
            let left = p + Self.up * 6.1 + a * 6.4
            let right = p + Self.up * 6.1 + b * 6.4
            let shade = i.isMultiple(of: 2) ? 0xfff8dc : accent
            face(left, top + a * 0.25, top + b * 0.25, right, shade)
            face(left - Self.up * 0.7, left, right, right - Self.up * 0.7, shade)
        }
        crown(p + Self.up * 8.53, V(0.58, 0.48, 0.58), 0xfff0ce)
        for sign: Float in [-1, 1] {
            let seat = p + V(2, 0.94, sign * 2.6)
            box(seat, V(7.6, 0.7, 2.7), 0xfaf1d4)
            box(seat + V(-2.8, 1.1, 0), V(1.3, 2.4, 2.5), accent)
            box(seat + V(0.43, 0.37, 0), V(4.8, 0.2, 2.1), accent)
        }
    }

    private func palm(_ p: V, seed: Int) {
        let elbow = p + V(0.75, 7, -0.75)
        let top = p + V(2, 15, 0.3)
        rod(p, elbow, 0.98, 0.68, 0x995732, sides: 8)
        rod(elbow, top, 0.71, 0.56, 0xb17440, sides: 8)
        for i in 0..<9 {
            let a = Float(i) * 2.4 + Float(seed)
            let dir = V(cos(a), 0, sin(a))
            let mid = top + dir * 4 + Self.up * Float(i % 3 + 1)
            let tip = top + dir * 8.1 - Self.up * Float(3 - i % 4)
            let shade = [0x308447, 0x61b842, 0x89c747][i % 3]
            rod(top, mid, 0.59, 1.53, shade, sides: 5)
            rod(mid, tip, 1.53, 0.16, shade, sides: 5)
        }
        for x: Float in [-0.73, 0.73] { crown(top + V(x, -1.1, 0.9), V(0.94, 1.18, 0.94), 0xae652d) }
    }

    func waterfront(_ map: GridCityMap, in root: SCNNode) {
        let half = map.metrics.cellSize / 2
        for (coord, feature) in map.terrain.sorted(by: { $0.key < $1.key }) {
            guard feature == .water, map.roads[coord] == nil else { continue }
            let center = map.metrics.worldCenter(of: coord, mapSize: map.size)
            for dir in CardinalDirection.allCases {
                let land = coord.neighbor(in: dir)
                guard map.size.contains(land), map.terrain[land] != .water else { continue }
                let normal = V(Float(coord.column - land.column), 0, Float(coord.row - land.row))
                let along = simd_cross(normal, Self.up)
                let beach = V(center.x, 0.15, center.z) - normal * half
                let tag = coord.column * 29 + coord.row
                if map.terrain[land] == .beach {
                    // Sample both ends in world coordinates to keep the
                    // wash and wet sand continuous across cell boundaries.
                    func lip(_ t: Float, _ band: Int) -> V {
                        let p = beach + along * t
                        let u = p.x + p.z
                        let swell = 5.4 + 1.75 * sin(u * 0.13) + 1.13 * cos(u * 0.36)
                        switch band {
                        case 0: return p + Self.up * 0.16 - normal * 0.5
                        case 1: return p + Self.up * 0.12 + normal * (swell - 1.7)
                        case 2: return p + Self.up * 0.09 + normal * swell
                        default: return p + Self.up * 0.04 + normal * (swell + 1.2 + 0.6 * sin(u * 0.58))
                        }
                    }
                    for i in 0..<8 {
                        let a = half * (Float(i) / 4 - 1)
                        let b = a + half / 4
                        for (j, color) in [0xeac581, 0xe6d7ad, 0xc0f2e8].enumerated() {
                            face(lip(a, j), lip(b, j), lip(b, j + 1), lip(a, j + 1), color)
                        }
                    }
                    // The beach access path is kept behind the sun loungers.
                    let origin = beach - normal * 16
                    for plank in -4...4 {
                        let pos = origin + along * Float(plank) * (half * 2 / 9)
                        box(
                            pos, normal * normal * 6 + along * along * 2.17 + V(0, 0.84, 0),
                            plank % 2 == 0 ? 0xce9152 : 0xe0a568)
                    }
                    if tag % 4 == 0 {
                        palm(beach - normal * 12, seed: tag)
                    } else if tag % 4 != 3 {
                        umbrella(beach - normal * 6.5, [0xee6340, 0x1dafbc, 0xffb42a][tag % 3])
                    }
                    if tag % 7 != 1 { continue }
                } else {
                    let bank = beach + normal * 0.62 + Self.up * 0.49
                    let axis = along * along
                    let cross = normal * normal
                    box(bank, axis * 20 + cross * 2 + V(0, 1.45, 0), 0x967e6b)
                    box(bank + Self.up * 0.78, axis * 20 + cross * 2.4 + V(0, 0.32, 0), 0xe1cdad)
                    if tag % 3 == 1 {
                        for i: Float in [-7, 7] {
                            let post = bank + along * i
                            rod(post, post + Self.up * 2.8, 0.59, 0.52, 0x315569)
                            rod(post + Self.up * 2.65, post + Self.up * 3.08, 0.59, 0.61, 0xffc147)
                        }
                    }
                    if tag % 3 != 0 { continue }
                }
                for j in 0..<4 {
                    let d = Self.seed(tag, j, 3)
                    let rock = beach + along * (Float(j) * 4 - 6) + normal * (2.1 + d * 3)
                    crown(rock, V(3.5, 2.9, 3.3) * (d + 0.5), j % 2 == 0 ? 0x738686 : 0x9c9e8b)
                }
            }
        }
        attach(to: root, name: "esplanade")
    }
}
