import SceneKit
import UIKit

/// Single source of truth for how the city looks.
///
/// The city is drawn the way isometric pixel art is drawn, not the way a 3D
/// scene is lit: there are no lights at all. Every surface takes one of three
/// fixed tones decided purely by which way the face points, and every solid
/// carries a thin dark outline. That is what keeps a dense Japanese roadside
/// townscape legible when a whole building is only forty pixels tall.
enum CityPalette: String, CaseIterable, Sendable {
    // Walls — the bright, slightly cool whites and creams of Japanese
    // suburban commercial architecture.
    case wallWhite, wallIvory, wallCream, wallSand, wallClay, wallBrick
    case wallSage, wallStone, wallSlate, wallConcrete, wallCharcoal

    // Roofs — flat sheet-metal blues and greys, plus tiled reds.
    case roofBlue, roofNavy, roofSlate, roofCharcoal, roofRed, roofTerracotta
    case roofForest, roofGreen, roofAmber, roofOcean, roofPlum, roofCopper

    // Glazing.
    case glassDeep, glassSky, glassTeal

    // Signage and brand colours.
    case brandBlue, brandRed, brandYellow, brandOrange, brandGold, signWhite

    // Ground surfaces.
    case asphalt, asphaltRoad, concretePad, kerb, lawn, gravel, poolWater, sandLot

    // Manufactured materials.
    case metalLight, metalDark, timber, rubber, safetyYellow

    // Foliage.
    case leafDeep, leafMid, leafLight

    var color: UIColor {
        switch self {
        case .wallWhite: Self.rgb(0xF3F3F0)
        case .wallIvory: Self.rgb(0xF7F2E4)
        case .wallCream: Self.rgb(0xEEE1C4)
        case .wallSand: Self.rgb(0xE3C68F)
        case .wallClay: Self.rgb(0xD08B62)
        case .wallBrick: Self.rgb(0xB05442)
        case .wallSage: Self.rgb(0xB6C79A)
        case .wallStone: Self.rgb(0xD3CCBC)
        case .wallSlate: Self.rgb(0x9CB2C0)
        case .wallConcrete: Self.rgb(0xC9C4B6)
        case .wallCharcoal: Self.rgb(0x555C66)

        case .roofBlue: Self.rgb(0x3D73AE)
        case .roofNavy: Self.rgb(0x2A4C77)
        case .roofSlate: Self.rgb(0x5A6674)
        case .roofCharcoal: Self.rgb(0x3B434E)
        case .roofRed: Self.rgb(0xBC4D3D)
        case .roofTerracotta: Self.rgb(0xD9673E)
        case .roofForest: Self.rgb(0x3F7A50)
        case .roofGreen: Self.rgb(0x63955A)
        case .roofAmber: Self.rgb(0xDFA141)
        case .roofOcean: Self.rgb(0x2F7091)
        case .roofPlum: Self.rgb(0x7A4A6E)
        case .roofCopper: Self.rgb(0x4CA795)

        case .glassDeep: Self.rgb(0x33556B)
        case .glassSky: Self.rgb(0x74B4D2)
        case .glassTeal: Self.rgb(0x4E93AB)

        case .brandBlue: Self.rgb(0x1C5CB8)
        case .brandRed: Self.rgb(0xD92A2A)
        case .brandYellow: Self.rgb(0xFAC924)
        case .brandOrange: Self.rgb(0xF07C2C)
        case .brandGold: Self.rgb(0xF5B335)
        case .signWhite: Self.rgb(0xFBFAF5)

        case .asphalt: Self.rgb(0x74736F)
        case .asphaltRoad: Self.rgb(0x69696A)
        case .concretePad: Self.rgb(0xC2BCAC)
        case .kerb: Self.rgb(0xCCC9C1)
        case .lawn: Self.rgb(0x73B04A)
        case .gravel: Self.rgb(0xB6A17C)
        case .poolWater: Self.rgb(0x46B8D8)
        case .sandLot: Self.rgb(0xD9BC88)

        case .metalLight: Self.rgb(0xD9D6CC)
        case .metalDark: Self.rgb(0x6A6F77)
        case .timber: Self.rgb(0x8A5F38)
        case .rubber: Self.rgb(0x2C2F35)
        case .safetyYellow: Self.rgb(0xF2C230)

        case .leafDeep: Self.rgb(0x2F6B36)
        case .leafMid: Self.rgb(0x4C8C3E)
        case .leafLight: Self.rgb(0x74B04A)
        }
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// Fixed-tone shading.
///
/// The approved style paints each face orientation one flat tone: top faces at
/// full local colour, the two elevations the camera can see stepped down, and
/// everything facing away darkest. That is produced by three axis-aligned
/// directional lights over a flat ambient floor rather than by a shader — the
/// result is identical, it survives asset rotation for free, and it gives the
/// chamfered edges a short gradient instead of a hard band.
enum CityShading {
    static let topTone: Float = 1.00
    static let leftTone: Float = 0.86
    static let rightTone: Float = 0.70
    static let underTone: Float = 0.46

    static let outlineColor = UIColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1)

    /// Everything not facing a light sits at this level.
    static var ambientIntensity: CGFloat { CGFloat(underTone) * 1_000 }
    /// Straight down onto every roof and every ground plane.
    static var topIntensity: CGFloat { CGFloat(topTone - underTone) * 1_000 }
    /// The camera sits at +x +z, so those are the two elevations on screen:
    /// +z reads as the left face and +x as the right one.
    static var leftIntensity: CGFloat { CGFloat(leftTone - underTone) * 1_000 }
    static var rightIntensity: CGFloat { CGFloat(rightTone - underTone) * 1_000 }

    /// Inverted-hull outline: the mesh pushed out along its own normals and
    /// drawn back-faces-only in near-black.
    ///
    /// Two constraints shaped this snippet. The width is baked in as a literal
    /// rather than passed as a `#pragma arguments` uniform — SceneKit fails to
    /// bind such a uniform on this entry point and fills the shell with its
    /// magenta error colour instead. And no vector type is ever declared,
    /// because `vec3`/`float3` each fail on one of SceneKit's two shader
    /// back ends; component-wise arithmetic compiles on both.
    ///
    /// The shell is never pushed downward: an asset's bounding box is the grid
    /// contract used by placement and hit testing, and a shell hanging below
    /// y = 0 would break it. Downward faces are invisible under this camera
    /// anyway.
    static func outlineModifier(width: Float) -> [SCNShaderModifierEntryPoint: String] {
        [
            .geometry: """
            #pragma body
            _geometry.position.x += _geometry.normal.x * \(width);
            _geometry.position.y += max(_geometry.normal.y, 0.0) * \(width);
            _geometry.position.z += _geometry.normal.z * \(width);
            """
        ]
    }

    /// Builds the three-tone rig into a scene. Call once.
    @MainActor
    static func installLightRig(in scene: SCNScene) {
        func directional(intensity: CGFloat, configure: (SCNNode) -> Void) {
            let light = SCNLight()
            light.type = .directional
            light.intensity = intensity
            light.color = UIColor.white
            light.castsShadow = false
            let node = SCNNode()
            node.light = light
            configure(node)
            scene.rootNode.addChildNode(node)
        }

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = ambientIntensity
        ambientLight.color = UIColor.white
        let ambient = SCNNode()
        ambient.light = ambientLight
        scene.rootNode.addChildNode(ambient)

        // Straight down: lights every roof and the whole ground plane.
        directional(intensity: topIntensity) { node in
            node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        }
        // From +z: the elevation that reads as the left face on screen.
        directional(intensity: leftIntensity) { node in
            node.position = SCNVector3(0, 0, 4_000)
            node.look(at: SCNVector3Zero, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        }
        // From +x: the elevation that reads as the right face on screen.
        directional(intensity: rightIntensity) { node in
            node.position = SCNVector3(4_000, 0, 0)
            node.look(at: SCNVector3Zero, up: SCNVector3(0, 1, 0), localFront: SCNVector3(0, 0, -1))
        }
    }
}

/// Shared material builder. Everything the scene draws goes through here so
/// materials are reused and no surface accidentally ships with SceneKit's
/// default lit shading.
@MainActor
final class CityMaterialLibrary {
    static let shared = CityMaterialLibrary()

    private var outlineCache: [Int: SCNMaterial] = [:]
    private var cache: [String: SCNMaterial] = [:]

    private init() {}

    func paint(_ paint: CityPalette) -> SCNMaterial {
        material(key: "paint:\(paint.rawValue)") { result in
            result.diffuse.contents = paint.color
        }
    }

    func color(_ color: UIColor, key: String) -> SCNMaterial {
        material(key: "color:\(key)") { result in
            result.diffuse.contents = color
        }
    }

    /// Unlit, untoned material for decals, markings and labels.
    func unlit(_ color: UIColor, key: String) -> SCNMaterial {
        material(key: "unlit:\(key)", toned: false) { result in
            result.diffuse.contents = color
        }
    }

    func textured(
        key: String,
        image: UIImage,
        tiling: CGFloat = 1,
        toned: Bool = true
    ) -> SCNMaterial {
        material(key: "tex:\(key)", toned: toned) { result in
            result.diffuse.contents = image
            result.diffuse.wrapS = .repeat
            result.diffuse.wrapT = .repeat
            result.diffuse.mipFilter = .linear
            result.diffuse.maxAnisotropy = 4
            if tiling != 1 {
                result.diffuse.contentsTransform = SCNMatrix4MakeScale(
                    Float(tiling), Float(tiling), 1
                )
            }
        }
    }

    /// Soft contact darkening under a mass. With no lights in the scene this
    /// is the only shadow there is, so it does all the grounding.
    func contactShadow() -> SCNMaterial {
        material(key: "contact-shadow", toned: false) { result in
            result.diffuse.contents = CityGroundArt.contactShadowTexture()
            result.blendMode = .alpha
            result.writesToDepthBuffer = false
        }
    }

    /// Black shell material for the inverted-hull outline pass. The width is
    /// compiled into the shader, so materials are cached per quantised width
    /// and swapped wholesale when the zoom changes.
    func outline(width: Float) -> SCNMaterial {
        let step = Int((width * 20).rounded())
        if let cached = outlineCache[step] { return cached }
        let result = SCNMaterial()
        result.diffuse.contents = CityShading.outlineColor
        result.lightingModel = .constant
        result.cullMode = .front
        result.isDoubleSided = false
        result.shaderModifiers = CityShading.outlineModifier(width: Float(step) / 20)
        outlineCache[step] = result
        return result
    }

    private func material(
        key: String,
        toned: Bool = true,
        configure: (SCNMaterial) -> Void
    ) -> SCNMaterial {
        if let cached = cache[key] { return cached }
        let result = SCNMaterial()
        configure(result)
        // Lambert against the three-tone rig: no specular, no ambient tint,
        // so a face's colour is exactly its local colour times its tone.
        result.lightingModel = toned ? .lambert : .constant
        result.locksAmbientWithDiffuse = true
        result.isDoubleSided = false
        cache[key] = result
        return result
    }
}

/// Outline construction shared by the building factory and the scene.
@MainActor
enum CityOutline {
    /// World-space line width at the 100% zoom baseline. The renderer scales
    /// this with the orthographic scale so it stays visually constant.
    static let baseWidth: Float = 0.55
    static let nodeName = "outline"

    /// Nodes that must never be outlined: they either define the exact grid
    /// footprint (so a shell would push the asset's bounding box past it) or
    /// they are alpha decals that a solid shell would blot out.
    static let excludedNames: Set<String> = [
        nodeName, "footprint-edge", "footprint-surface", "contact-shadow"
    ]

    /// Wraps every direct geometry child of `host` in a black shell. Only the
    /// major masses are outlined: adding a shell to each small prop doubles
    /// the draw calls for detail nobody can resolve at map zoom.
    static func wrapMajorMasses(of host: SCNNode) {
        var shells: [SCNNode] = []
        for node in host.childNodes {
            guard !excludedNames.contains(node.name ?? ""),
                  let geometry = node.geometry,
                  let copy = geometry.copy() as? SCNGeometry else { continue }
            let ink = CityMaterialLibrary.shared.outline(width: currentWidth)
            copy.materials = Array(repeating: ink, count: max(1, geometry.materials.count))
            let shell = SCNNode(geometry: copy)
            shell.name = nodeName
            shell.transform = node.transform
            shell.castsShadow = false
            shells.append(shell)
        }
        for shell in shells { host.addChildNode(shell) }
    }

    /// Width every shell built from now on will use. Assets are cloned from
    /// cached templates, so this is read at template-build time and the whole
    /// scene is re-inked by `restyle(_:)` when the zoom step changes.
    private(set) static var currentWidth: Float = baseWidth

    /// Re-inks every outline shell already in the scene to `width`.
    @MainActor
    static func restyle(_ root: SCNNode, width: Float) {
        guard abs(width - currentWidth) > 0.02 else { return }
        currentWidth = width
        let ink = CityMaterialLibrary.shared.outline(width: width)
        root.enumerateChildNodes { node, _ in
            guard node.name == nodeName, let geometry = node.geometry else { return }
            geometry.materials = Array(repeating: ink, count: max(1, geometry.materials.count))
        }
    }
}

/// Sky and horizon treatment.
@MainActor
enum CitySkyArt {
    /// A clean, bright daytime sky. Flat enough not to compete with the flat
    /// shading, graded enough to separate the horizon from the map edge.
    static func backgroundImage() -> UIImage {
        if let cached = cache { return cached }
        let size = CGSize(width: 8, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [
                UIColor(red: 0.44, green: 0.72, blue: 0.90, alpha: 1).cgColor,
                UIColor(red: 0.62, green: 0.83, blue: 0.94, alpha: 1).cgColor,
                UIColor(red: 0.84, green: 0.92, blue: 0.95, alpha: 1).cgColor
            ]
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: [0, 0.55, 1]
            )!
            context.cgContext.drawLinearGradient(
                gradient,
                start: .zero,
                end: CGPoint(x: 0, y: size.height),
                options: []
            )
        }
        cache = image
        return image
    }

    static let hazeColor = UIColor(red: 0.82, green: 0.91, blue: 0.95, alpha: 1)

    private static var cache: UIImage?
}
