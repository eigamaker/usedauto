import SceneKit
import SwiftUI

// MARK: - Variants

/// Four candidate render styles for the same subject: a Japanese roadside
/// used-car lot. The programme, props and density are identical in every
/// tile — a low glazed showroom, a service bay, three rows of stock, a line of
/// nobori banners, a pylon sign, a power pole and the street in front — so the
/// only thing being compared is how the surfaces are shaded and outlined.
enum DesignLabVariant: String, CaseIterable, Identifiable {
    case pixelFlat
    case flatSoft
    case animeToon
    case sculpted

    var id: String { rawValue }

    var letter: String {
        switch self {
        case .pixelFlat: "A"
        case .flatSoft: "B"
        case .animeToon: "C"
        case .sculpted: "D"
        }
    }

    var title: String {
        switch self {
        case .pixelFlat: "ドット絵フラット"
        case .flatSoft: "フラット＋やわ影"
        case .animeToon: "アニメ塗り＋太縁"
        case .sculpted: "半立体（現状系）"
        }
    }

    var subtitle: String {
        switch self {
        case .pixelFlat: "面ごと3トーン・細い黒縁"
        case .flatSoft: "輪郭なし・彩度高め・軽い陰影"
        case .animeToon: "2段トゥーン・太い黒縁"
        case .sculpted: "接地AO・リムライト（比較用）"
        }
    }
}

// MARK: - SwiftUI shell

struct DesignLabView: View {
    @State private var focused: DesignLabVariant?

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.15, blue: 0.22), Color(red: 0.05, green: 0.08, blue: 0.13)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("描画スタイル比較 — 国道沿いの中古車販売店")
                        .font(.headline).foregroundStyle(.white)
                    Text("題材・小物・密度は全部同じ。陰影と輪郭の付け方だけを変えています。タップで拡大。")
                        .font(.caption2).foregroundStyle(.white.opacity(0.65))

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(DesignLabVariant.allCases) { variant in
                            VStack(spacing: 0) {
                                DesignLabPreview(variant: variant)
                                    .frame(height: 215)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(variant.letter)  \(variant.title)")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(.white)
                                    Text(variant.subtitle)
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(.white.opacity(0.6))
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.07))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(.white.opacity(0.14), lineWidth: 1)
                            )
                            .onTapGesture { focused = variant }
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .sheet(item: $focused) { variant in
            ZStack {
                Color(red: 0.07, green: 0.10, blue: 0.15).ignoresSafeArea()
                VStack(spacing: 8) {
                    DesignLabPreview(variant: variant, zoom: 1.6)
                    Text("\(variant.letter)  \(variant.title) — \(variant.subtitle)")
                        .font(.footnote.bold()).foregroundStyle(.white)
                        .padding(.bottom, 18)
                }
            }
        }
    }
}

private struct DesignLabPreview: UIViewRepresentable {
    let variant: DesignLabVariant
    var zoom: CGFloat = 1

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = DesignLabBuilder.makeScene(variant, zoom: zoom)
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.rendersContinuously = false
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {}
}

// MARK: - Scene assembly

@MainActor
enum DesignLabBuilder {
    /// A roadside lot is wide and shallow: most of it is stock, not building.
    static let lotWidth: Float = 92
    static let lotDepth: Float = 58

    static func makeScene(_ variant: DesignLabVariant, zoom: CGFloat = 1) -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = UIColor.clear

        let stage = RoadsideLot.build(width: lotWidth, depth: lotDepth)
        scene.rootNode.addChildNode(stage)

        switch variant {
        case .pixelFlat:
            LabShading.applyFacetTones(to: stage)
            LabShading.addOutline(to: stage, thickness: 0.5)
        case .flatSoft:
            LabShading.applySoftFlat(to: stage)
        case .animeToon:
            LabShading.applyToon(to: stage)
            LabShading.addOutline(to: stage, thickness: 0.95)
        case .sculpted:
            LabShading.applySculpted(to: stage)
        }

        // A and C carry their own tones, so they only need a flat white fill
        // to avoid SceneKit's default black. B and D use the real rig.
        let usesRealLighting = variant == .flatSoft || variant == .sculpted

        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = usesRealLighting ? 640 : 1_000
        ambient.color = usesRealLighting
            ? UIColor(red: 0.72, green: 0.81, blue: 0.96, alpha: 1)
            : UIColor.white
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        if usesRealLighting {
            let key = SCNLight()
            key.type = .directional
            key.intensity = variant == .flatSoft ? 760 : 1_100
            key.color = UIColor(red: 1.00, green: 0.96, blue: 0.86, alpha: 1)
            key.castsShadow = variant == .sculpted
            key.shadowMode = .deferred
            key.shadowMapSize = CGSize(width: 1_024, height: 1_024)
            key.shadowSampleCount = 8
            key.shadowRadius = 4
            key.shadowColor = UIColor(red: 0.12, green: 0.15, blue: 0.30, alpha: 0.42)
            key.shadowBias = 4
            key.automaticallyAdjustsShadowProjection = false
            key.orthographicScale = 80
            key.zNear = 10
            key.zFar = 500
            let keyNode = SCNNode()
            keyNode.light = key
            keyNode.position = SCNVector3(-90, 120, -70)
            keyNode.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(keyNode)
        } else {
            // The toon variant still needs a directional light to band against.
            let key = SCNLight()
            key.type = .directional
            key.intensity = variant == .animeToon ? 700 : 0
            key.color = UIColor.white
            let keyNode = SCNNode()
            keyNode.light = key
            keyNode.position = SCNVector3(-90, 120, -70)
            keyNode.look(at: SCNVector3Zero)
            scene.rootNode.addChildNode(keyNode)
        }

        let camera = SCNCamera()
        camera.usesOrthographicProjection = true
        camera.orthographicScale = Double(47 / max(0.4, zoom))
        camera.zNear = 1
        camera.zFar = 1_200
        let cameraNode = SCNNode()
        cameraNode.camera = camera
        // 2:1 dimetric — the projection isometric pixel art is drawn on, and
        // the one the reference screenshot uses. atan(0.5) ≈ 26.565°.
        let elevation = Float(26.565) * Float.pi / 180
        let azimuth = Float(45) * Float.pi / 180
        let distance: Float = 340
        let horizontal = distance * cos(elevation)
        cameraNode.position = SCNVector3(
            sin(azimuth) * horizontal,
            distance * sin(elevation),
            cos(azimuth) * horizontal
        )
        cameraNode.look(at: SCNVector3(0, 4, 0))
        scene.rootNode.addChildNode(cameraNode)

        return scene
    }
}

// MARK: - The subject: a roadside used-car lot

@MainActor
enum RoadsideLot {
    static func build(width w: Float, depth d: Float) -> SCNNode {
        let root = SCNNode()
        let ink = LabInk.self

        // --- Ground: asphalt forecourt, kerb, pavement, then the road.
        root.addChildNode(LabMesh.groundSlab(
            w: w, h: 1.2, d: d, texture: LabArt.forecourt(), side: ink.kerb,
            at: SCNVector3(0, 0.6, 0)
        ))
        root.addChildNode(LabMesh.groundSlab(
            w: w, h: 1.1, d: 9.0, texture: LabArt.pavement(), side: ink.kerb,
            at: SCNVector3(0, 0.55, d / 2 + 4.5)
        ))
        root.addChildNode(LabMesh.groundSlab(
            w: w, h: 0.9, d: 26.0, texture: LabArt.roadway(), side: ink.asphaltDark,
            at: SCNVector3(0, 0.45, d / 2 + 22.0)
        ))
        root.addChildNode(LabMesh.groundSlab(
            w: w, h: 1.0, d: 12.0, texture: LabArt.turf(), side: ink.soil,
            at: SCNVector3(0, 0.5, -d / 2 - 6.0)
        ))

        // --- Showroom: low, wide, fully glazed, with a big sign band.
        let showW: Float = 34, showD: Float = 19, showH: Float = 13
        let showX = -w * 0.27, showZ = -d * 0.22
        root.addChildNode(LabMesh.texturedBox(
            w: showW, h: showH, d: showD, r: 0.35,
            texture: LabArt.showroomGlass(), side: ink.wallWhite,
            at: SCNVector3(showX, 1.2 + showH / 2, showZ)
        ))
        root.addChildNode(LabMesh.texturedBox(
            w: showW + 1.6, h: 4.6, d: showD + 1.6, r: 0.3,
            texture: LabArt.showroomSign(), side: ink.brandBlue,
            at: SCNVector3(showX, 1.2 + showH + 2.3, showZ)
        ))
        root.addChildNode(LabMesh.roundedBox(
            w: showW + 2.8, h: 1.0, d: showD + 2.8, r: 0.25, color: ink.wallWhite,
            at: SCNVector3(showX, 1.2 + showH + 5.1, showZ)
        ))
        root.addChildNode(LabMesh.roundedBox(
            w: 6.0, h: 2.4, d: 4.4, r: 0.3, color: ink.metal,
            at: SCNVector3(showX + 9, 1.2 + showH + 6.8, showZ - 3)
        ))
        // Corner tower sign with vertical Japanese lettering.
        root.addChildNode(LabMesh.roundedBox(
            w: 1.4, h: 24.0, d: 1.4, r: 0.2, color: ink.poleGrey,
            at: SCNVector3(showX - showW / 2 - 1, 1.2 + 12.0, showZ + showD / 2 - 1)
        ))
        root.addChildNode(LabMesh.texturedBox(
            w: 3.2, h: 15.0, d: 1.2, r: 0.15,
            texture: LabArt.towerSign(), side: ink.brandRed,
            at: SCNVector3(showX - showW / 2 - 1, 1.2 + 20.0, showZ + showD / 2 - 1)
        ))

        // --- Service bay behind the showroom.
        root.addChildNode(LabMesh.texturedBox(
            w: 26, h: 11, d: 16, r: 0.35,
            texture: LabArt.serviceBay(), side: ink.roofBlue,
            at: SCNVector3(w * 0.08, 1.2 + 5.5, -d * 0.28)
        ))
        root.addChildNode(LabMesh.roundedBox(
            w: 27.6, h: 1.2, d: 17.6, r: 0.25, color: ink.roofBlue,
            at: SCNVector3(w * 0.08, 1.2 + 11.6, -d * 0.28)
        ))

        // --- Prefab office on the right, as on any real lot.
        root.addChildNode(LabMesh.texturedBox(
            w: 15, h: 9, d: 11, r: 0.3,
            texture: LabArt.prefabOffice(), side: ink.wallCream,
            at: SCNVector3(w * 0.38, 1.2 + 4.5, -d * 0.16)
        ))
        root.addChildNode(LabMesh.roundedBox(
            w: 16.4, h: 1.1, d: 12.4, r: 0.25, color: ink.roofRed,
            at: SCNVector3(w * 0.38, 1.2 + 9.6, -d * 0.16)
        ))

        // --- Stock: three dense rows, which is what makes a lot read as a lot.
        let colours: [UIColor] = [
            ink.carRed, ink.carWhite, ink.carSilver, ink.carBlue, ink.carBlack,
            ink.carYellow, ink.carGreen, ink.carWhite, ink.carRed, ink.carSilver,
            ink.carBlue, ink.carBlack, ink.carWhite, ink.carYellow, ink.carSilver,
            ink.carRed
        ]
        var index = 0
        let rows: [(count: Int, start: Float, span: Float, z: Float)] = [
            (6, -w * 0.46, w * 0.92, d * 0.32),
            (6, -w * 0.46, w * 0.92, d * 0.13),
            (4, w * 0.00, w * 0.46, -d * 0.06)
        ]
        for row in rows {
            for slot in 0..<row.count {
                let x = row.start + row.span * (Float(slot) + 0.5) / Float(row.count)
                root.addChildNode(LabProps.car(x: x, z: row.z, color: colours[index % colours.count]))
                index += 1
            }
        }

        // --- Nobori banners along the street edge: the genre's signature.
        for slot in 0..<7 {
            let x = -w * 0.46 + w * 0.92 * Float(slot) / 6
            root.addChildNode(LabProps.nobori(
                x: x, z: d / 2 - 3.0,
                colour: slot.isMultiple(of: 2) ? ink.brandRed : ink.brandYellow
            ))
        }

        // --- Street furniture.
        root.addChildNode(LabProps.pylonSign(x: w * 0.44, z: d / 2 - 6))
        root.addChildNode(LabProps.powerPole(x: -w * 0.50, z: d / 2 + 6))
        root.addChildNode(LabProps.vendingMachines(x: w * 0.26, z: -d * 0.02))
        root.addChildNode(LabProps.flagPennants(width: w * 0.86, z: d / 2 - 9, height: 13))
        for x in [-w * 0.44, -w * 0.14, w * 0.18, w * 0.46] {
            root.addChildNode(LabProps.streetTree(x: x, z: d / 2 + 4.5))
        }
        root.addChildNode(LabProps.hedgeRun(x: 0, z: -d / 2 - 1.0, width: w * 0.92))

        return root
    }
}

// MARK: - Shading strategies

@MainActor
enum LabShading {
    /// Pure per-facet tones: the top plane is full brightness and the two
    /// visible side planes step down. No lights are involved, which is exactly
    /// how isometric pixel art is shaded.
    private static let facetTones = """
    #pragma body
    float3 wn = normalize((u_inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    float tone = 0.72;
    if (wn.y > 0.55) {
        tone = 1.0;
    } else if (wn.y < -0.55) {
        tone = 0.44;
    } else if (abs(wn.x) > abs(wn.z)) {
        tone = wn.x > 0.0 ? 0.70 : 0.86;
    } else {
        tone = wn.z > 0.0 ? 0.86 : 0.70;
    }
    _surface.diffuse.rgb *= tone;
    """

    /// Lambert with a high ambient floor: readable volume, no drama.
    private static let softFlat = """
    #pragma body
    float3 wn = normalize((u_inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    _surface.diffuse.rgb *= mix(1.0, 1.06, clamp(wn.y, 0.0, 1.0));
    _surface.diffuse.rgb *= mix(1.0, 0.72, clamp(-wn.y, 0.0, 1.0));
    """

    private static let toonLighting = """
    #pragma body
    float ndl = clamp(dot(_surface.normal, _light.direction), 0.0, 1.0);
    float band = ndl > 0.50 ? 1.0 : 0.62;
    _lightingContribution.diffuse += _light.intensity.rgb * band;
    """

    private static let sculpted = """
    #pragma body
    float4 wp = u_inverseViewTransform * float4(_surface.position, 1.0);
    float3 wn = normalize((u_inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
    float lift = smoothstep(0.0, 1.0, clamp(wp.y / 16.0, 0.0, 1.0));
    float vertical = 1.0 - clamp(abs(wn.y), 0.0, 1.0);
    float3 occluded = _surface.diffuse.rgb * float3(0.52, 0.57, 0.74);
    _surface.diffuse.rgb = mix(
        _surface.diffuse.rgb,
        mix(occluded, _surface.diffuse.rgb, 0.30 + 0.70 * lift),
        vertical
    );
    _surface.diffuse.rgb *= mix(1.0, 0.52, clamp(-wn.y, 0.0, 1.0));
    float facing = clamp(dot(normalize(_surface.normal), normalize(_surface.view)), 0.0, 1.0);
    _surface.emission.rgb += float3(1.00, 0.90, 0.70) * pow(1.0 - facing, 3.5) * 0.20;
    """

    static func applyFacetTones(to root: SCNNode) {
        forEachMaterial(root) { material in
            material.lightingModel = .constant
            material.shaderModifiers = [.surface: facetTones]
        }
    }

    static func applySoftFlat(to root: SCNNode) {
        forEachMaterial(root) { material in
            material.lightingModel = .lambert
            material.shaderModifiers = [.surface: softFlat]
        }
    }

    static func applyToon(to root: SCNNode) {
        forEachMaterial(root) { material in
            material.lightingModel = .lambert
            material.shaderModifiers = [.lightingModel: toonLighting]
        }
    }

    static func applySculpted(to root: SCNNode) {
        forEachMaterial(root) { material in
            material.lightingModel = .blinn
            material.shaderModifiers = [.surface: sculpted]
        }
    }

    /// Inverted-hull outline. Ground plates are skipped — an outline around the
    /// tarmac would read as a border, not as linework.
    static func addOutline(to root: SCNNode, thickness: Float) {
        var shells: [(SCNNode, SCNNode)] = []
        root.enumerateChildNodes { node, _ in
            guard node.name != "outline", node.name != "flat",
                  let geometry = node.geometry,
                  let copy = geometry.copy() as? SCNGeometry,
                  let parent = node.parent else { return }
            let ink = SCNMaterial()
            ink.diffuse.contents = UIColor(red: 0.10, green: 0.11, blue: 0.15, alpha: 1)
            ink.lightingModel = .constant
            ink.cullMode = .front
            ink.shaderModifiers = [
                .geometry: """
                #pragma body
                _geometry.position.xyz += normalize(_geometry.normal) * \(thickness);
                """
            ]
            copy.materials = Array(repeating: ink, count: max(1, geometry.materials.count))
            let shell = SCNNode(geometry: copy)
            shell.name = "outline"
            shell.transform = node.transform
            shell.castsShadow = false
            shells.append((parent, shell))
        }
        for (parent, shell) in shells { parent.addChildNode(shell) }
    }

    private static func forEachMaterial(_ root: SCNNode, _ body: (SCNMaterial) -> Void) {
        var seen: Set<ObjectIdentifier> = []
        root.enumerateChildNodes { node, _ in
            for material in node.geometry?.materials ?? [] where seen.insert(ObjectIdentifier(material)).inserted {
                body(material)
            }
        }
    }
}

// MARK: - Palette

@MainActor
enum LabInk {
    static let wallWhite = UIColor(red: 0.95, green: 0.95, blue: 0.93, alpha: 1)
    static let wallCream = UIColor(red: 0.93, green: 0.88, blue: 0.76, alpha: 1)
    static let roofBlue = UIColor(red: 0.24, green: 0.45, blue: 0.68, alpha: 1)
    static let roofRed = UIColor(red: 0.74, green: 0.30, blue: 0.24, alpha: 1)
    static let brandBlue = UIColor(red: 0.11, green: 0.36, blue: 0.72, alpha: 1)
    static let brandRed = UIColor(red: 0.85, green: 0.16, blue: 0.16, alpha: 1)
    static let brandYellow = UIColor(red: 0.98, green: 0.79, blue: 0.14, alpha: 1)
    static let kerb = UIColor(red: 0.80, green: 0.79, blue: 0.76, alpha: 1)
    static let asphaltDark = UIColor(red: 0.38, green: 0.38, blue: 0.39, alpha: 1)
    static let soil = UIColor(red: 0.48, green: 0.38, blue: 0.26, alpha: 1)
    static let poleGrey = UIColor(red: 0.62, green: 0.62, blue: 0.62, alpha: 1)
    static let metal = UIColor(red: 0.72, green: 0.73, blue: 0.72, alpha: 1)
    static let glass = UIColor(red: 0.32, green: 0.52, blue: 0.64, alpha: 1)
    static let rubber = UIColor(red: 0.16, green: 0.16, blue: 0.18, alpha: 1)
    static let leaf = UIColor(red: 0.30, green: 0.58, blue: 0.26, alpha: 1)
    static let leafDark = UIColor(red: 0.19, green: 0.42, blue: 0.19, alpha: 1)
    static let timber = UIColor(red: 0.45, green: 0.31, blue: 0.20, alpha: 1)

    static let carRed = UIColor(red: 0.80, green: 0.19, blue: 0.18, alpha: 1)
    static let carWhite = UIColor(red: 0.93, green: 0.93, blue: 0.92, alpha: 1)
    static let carSilver = UIColor(red: 0.68, green: 0.70, blue: 0.72, alpha: 1)
    static let carBlue = UIColor(red: 0.20, green: 0.40, blue: 0.70, alpha: 1)
    static let carBlack = UIColor(red: 0.22, green: 0.23, blue: 0.26, alpha: 1)
    static let carYellow = UIColor(red: 0.93, green: 0.74, blue: 0.16, alpha: 1)
    static let carGreen = UIColor(red: 0.25, green: 0.53, blue: 0.36, alpha: 1)
}

// MARK: - Mesh helpers

@MainActor
enum LabMesh {
    static func material(_ color: UIColor) -> SCNMaterial {
        let result = SCNMaterial()
        result.diffuse.contents = color
        result.lightingModel = .lambert
        result.locksAmbientWithDiffuse = true
        return result
    }

    static func textureMaterial(_ image: UIImage) -> SCNMaterial {
        let result = SCNMaterial()
        result.diffuse.contents = image
        result.diffuse.wrapS = .clamp
        result.diffuse.wrapT = .clamp
        result.lightingModel = .lambert
        result.locksAmbientWithDiffuse = true
        return result
    }

    static func roundedBox(
        w: Float, h: Float, d: Float, r: Float, color: UIColor, at position: SCNVector3
    ) -> SCNNode {
        let geometry = SCNBox(
            width: CGFloat(w), height: CGFloat(h), length: CGFloat(d),
            chamferRadius: CGFloat(max(0, min(r, min(w, min(h, d)) / 2.05)))
        )
        geometry.chamferSegmentCount = 2
        geometry.firstMaterial = material(color)
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    static func texturedBox(
        w: Float, h: Float, d: Float, r: Float,
        texture: UIImage, side: UIColor, at position: SCNVector3
    ) -> SCNNode {
        let geometry = SCNBox(
            width: CGFloat(w), height: CGFloat(h), length: CGFloat(d),
            chamferRadius: CGFloat(max(0, min(r, min(w, min(h, d)) / 2.05)))
        )
        geometry.chamferSegmentCount = 2
        let face = textureMaterial(texture)
        let top = material(side)
        geometry.materials = [face, face, face, face, top, top]
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    /// Flat ground plate: textured on top, plain on the edges. Named "flat"
    /// so the outline pass leaves it alone.
    static func groundSlab(
        w: Float, h: Float, d: Float, texture: UIImage, side: UIColor, at position: SCNVector3
    ) -> SCNNode {
        let geometry = SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: 0)
        let face = textureMaterial(texture)
        let edge = material(side)
        geometry.materials = [edge, edge, edge, edge, face, edge]
        let node = SCNNode(geometry: geometry)
        node.name = "flat"
        node.position = position
        node.castsShadow = false
        return node
    }

    static func cylinder(r: Float, h: Float, color: UIColor, at position: SCNVector3) -> SCNNode {
        let geometry = SCNCylinder(radius: CGFloat(r), height: CGFloat(h))
        geometry.radialSegmentCount = 10
        geometry.firstMaterial = material(color)
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    static func sphere(r: Float, color: UIColor, at position: SCNVector3) -> SCNNode {
        let geometry = SCNSphere(radius: CGFloat(r))
        geometry.segmentCount = 10
        geometry.firstMaterial = material(color)
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }
}

// MARK: - Props

@MainActor
enum LabProps {
    /// A compact hatchback at roadside-lot scale: ~9 units long, so six of
    /// them fill a 92-unit frontage the way a real lot does.
    static func car(x: Float, z: Float, color: UIColor) -> SCNNode {
        let car = SCNNode()
        let body = SCNBox(width: 9.0, height: 2.4, length: 4.2, chamferRadius: 0.7)
        body.chamferSegmentCount = 2
        body.firstMaterial = LabMesh.material(color)
        let bodyNode = SCNNode(geometry: body)
        bodyNode.position.y = 1.9
        car.addChildNode(bodyNode)

        let cabin = SCNBox(width: 4.6, height: 2.0, length: 3.6, chamferRadius: 0.6)
        cabin.chamferSegmentCount = 2
        cabin.firstMaterial = LabMesh.material(LabInk.glass)
        let cabinNode = SCNNode(geometry: cabin)
        cabinNode.position = SCNVector3(-0.5, 3.7, 0)
        car.addChildNode(cabinNode)

        for sz in [-1.0 as Float, 1.0] {
            let wheels = SCNBox(width: 7.2, height: 1.3, length: 0.7, chamferRadius: 0.4)
            wheels.firstMaterial = LabMesh.material(LabInk.rubber)
            let node = SCNNode(geometry: wheels)
            node.position = SCNVector3(0, 0.85, sz * 1.9)
            car.addChildNode(node)
        }
        // Stock is parked nose-in, i.e. across the frontage.
        car.eulerAngles.y = .pi / 2
        car.position = SCNVector3(x, 1.2, z)
        return car
    }

    /// Nobori: the tall narrow banner every Japanese roadside lot is lined
    /// with. Nothing else says "car dealership on a national route" faster.
    static func nobori(x: Float, z: Float, colour: UIColor) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(LabMesh.cylinder(
            r: 0.26, h: 11, color: LabInk.wallWhite, at: SCNVector3(x, 6.7, z)
        ))
        node.addChildNode(LabMesh.roundedBox(
            w: 0.45, h: 0.7, d: 3.2, r: 0.1, color: LabInk.wallWhite,
            at: SCNVector3(x, 11.8, z + 1.6)
        ))
        node.addChildNode(LabMesh.texturedBox(
            w: 0.45, h: 7.2, d: 3.0, r: 0.05,
            texture: LabArt.noboriCloth(colour), side: colour,
            at: SCNVector3(x, 7.8, z + 1.6)
        ))
        return node
    }

    /// Roadside pylon: tall mast, back-lit panel with Japanese lettering.
    static func pylonSign(x: Float, z: Float) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(LabMesh.roundedBox(
            w: 1.8, h: 30, d: 1.8, r: 0.2, color: LabInk.poleGrey,
            at: SCNVector3(x, 16.2, z)
        ))
        node.addChildNode(LabMesh.texturedBox(
            w: 14.0, h: 9.0, d: 1.8, r: 0.2,
            texture: LabArt.pylonPanel(), side: LabInk.brandRed,
            at: SCNVector3(x, 28.0, z)
        ))
        node.addChildNode(LabMesh.roundedBox(
            w: 15.0, h: 1.0, d: 2.4, r: 0.15, color: LabInk.wallWhite,
            at: SCNVector3(x, 33.0, z)
        ))
        return node
    }

    static func powerPole(x: Float, z: Float) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(LabMesh.cylinder(
            r: 0.8, h: 40, color: LabInk.poleGrey, at: SCNVector3(x, 21.2, z)
        ))
        for (y, span) in [(36.0 as Float, 11.0 as Float), (31.5, 8.5)] {
            node.addChildNode(LabMesh.roundedBox(
                w: 0.8, h: 0.8, d: span, r: 0.1, color: LabInk.poleGrey,
                at: SCNVector3(x, y, z)
            ))
        }
        node.addChildNode(LabMesh.roundedBox(
            w: 3.4, h: 3.4, d: 3.4, r: 0.4, color: LabInk.metal,
            at: SCNVector3(x, 26.5, z)
        ))
        return node
    }

    static func vendingMachines(x: Float, z: Float) -> SCNNode {
        let node = SCNNode()
        for (index, colour) in [LabInk.brandRed, LabInk.brandBlue].enumerated() {
            node.addChildNode(LabMesh.texturedBox(
                w: 4.2, h: 7.2, d: 2.6, r: 0.2,
                texture: LabArt.vendingFront(colour), side: colour,
                at: SCNVector3(x + Float(index) * 4.6, 1.2 + 3.6, z)
            ))
        }
        return node
    }

    /// Triangular pennant bunting strung across the frontage.
    static func flagPennants(width: Float, z: Float, height: Float) -> SCNNode {
        let node = SCNNode()
        let colours = [LabInk.brandRed, LabInk.brandYellow, LabInk.brandBlue, LabInk.wallWhite]
        let count = 14
        for index in 0..<count {
            let x = -width / 2 + width * Float(index) / Float(count - 1)
            let sag = sin(Float(index) / Float(count - 1) * Float.pi) * 2.2
            node.addChildNode(LabMesh.roundedBox(
                w: width / Float(count) * 0.5, h: 2.2, d: 0.25, r: 0.05,
                color: colours[index % colours.count],
                at: SCNVector3(x, height - sag, z)
            ))
        }
        return node
    }

    static func streetTree(x: Float, z: Float) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(LabMesh.cylinder(
            r: 0.7, h: 6.0, color: LabInk.timber, at: SCNVector3(x, 3.6, z)
        ))
        node.addChildNode(LabMesh.sphere(r: 4.2, color: LabInk.leafDark, at: SCNVector3(x, 8.6, z)))
        node.addChildNode(LabMesh.sphere(r: 3.0, color: LabInk.leaf, at: SCNVector3(x - 1.4, 11.0, z + 1.0)))
        node.addChildNode(LabMesh.roundedBox(
            w: 4.6, h: 0.9, d: 4.6, r: 0.2, color: LabInk.soil, at: SCNVector3(x, 1.2, z)
        ))
        return node
    }

    static func hedgeRun(x: Float, z: Float, width: Float) -> SCNNode {
        LabMesh.roundedBox(
            w: width, h: 3.4, d: 3.0, r: 0.9, color: LabInk.leafDark,
            at: SCNVector3(x, 2.6, z)
        )
    }
}

// MARK: - Textures

@MainActor
enum LabArt {
    private static var cache: [String: UIImage] = [:]

    static func forecourt() -> UIImage {
        make("forecourt", 256, 160) { size, _ in
            UIColor(red: 0.45, green: 0.45, blue: 0.46, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var random = CityGroundArt.SeededGenerator(seed: 12)
            for _ in 0..<220 {
                UIColor(white: random.unit() > 0.5 ? 1 : 0, alpha: 0.045).setFill()
                UIRectFill(CGRect(
                    x: random.unit() * size.width, y: random.unit() * size.height,
                    width: 2 + random.unit() * 5, height: 2 + random.unit() * 5
                ))
            }
            UIColor(white: 0.95, alpha: 0.9).setFill()
            // Bay lines matching the three stock rows.
            for row in 0..<3 {
                let y = size.height * (0.14 + CGFloat(row) * 0.29)
                UIRectFill(CGRect(x: 0, y: y, width: size.width, height: 2.4))
                for slot in 0...14 {
                    let x = size.width * CGFloat(slot) / 14
                    UIRectFill(CGRect(x: x - 1.2, y: y, width: 2.4, height: size.height * 0.19))
                }
            }
        }
    }

    static func pavement() -> UIImage {
        make("pavement", 256, 40) { size, _ in
            UIColor(red: 0.83, green: 0.82, blue: 0.79, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.70, green: 0.69, blue: 0.66, alpha: 1).setFill()
            for index in 0...16 {
                UIRectFill(CGRect(x: size.width * CGFloat(index) / 16 - 1, y: 0, width: 2, height: size.height))
            }
            UIRectFill(CGRect(x: 0, y: size.height / 2 - 1, width: size.width, height: 2))
            // Tactile paving strip, as on any Japanese footpath.
            UIColor(red: 0.93, green: 0.80, blue: 0.22, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.62, width: size.width, height: size.height * 0.16))
        }
    }

    static func roadway() -> UIImage {
        make("roadway", 256, 112) { size, _ in
            UIColor(red: 0.41, green: 0.41, blue: 0.42, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var random = CityGroundArt.SeededGenerator(seed: 21)
            for _ in 0..<170 {
                UIColor(white: random.unit() > 0.5 ? 1 : 0, alpha: 0.04).setFill()
                UIRectFill(CGRect(
                    x: random.unit() * size.width, y: random.unit() * size.height,
                    width: 2 + random.unit() * 5, height: 2 + random.unit() * 5
                ))
            }
            UIColor(white: 0.95, alpha: 0.92).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.05, width: size.width, height: 3))
            UIRectFill(CGRect(x: 0, y: size.height * 0.93, width: size.width, height: 3))
            var x: CGFloat = 0
            while x < size.width {
                UIRectFill(CGRect(x: x, y: size.height * 0.28, width: size.width / 14, height: 3))
                UIRectFill(CGRect(x: x, y: size.height * 0.70, width: size.width / 14, height: 3))
                x += size.width / 7
            }
            UIColor(red: 0.96, green: 0.82, blue: 0.20, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: size.height * 0.47, width: size.width, height: 3))
            UIRectFill(CGRect(x: 0, y: size.height * 0.53, width: size.width, height: 3))
        }
    }

    static func turf() -> UIImage {
        make("turf", 128, 128) { size, _ in
            UIColor(red: 0.45, green: 0.69, blue: 0.29, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var random = CityGroundArt.SeededGenerator(seed: 5)
            for _ in 0..<150 {
                UIColor(
                    red: 0.30 + random.unit() * 0.26, green: 0.55 + random.unit() * 0.22,
                    blue: 0.20 + random.unit() * 0.14, alpha: 0.55
                ).setFill()
                UIRectFill(CGRect(
                    x: random.unit() * size.width, y: random.unit() * size.height,
                    width: 2 + random.unit() * 5, height: 2 + random.unit() * 5
                ))
            }
        }
    }

    static func showroomGlass() -> UIImage {
        make("showroom", 256, 128) { size, _ in
            UIColor(red: 0.94, green: 0.94, blue: 0.92, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let glazing = CGRect(x: 6, y: size.height * 0.20, width: size.width - 12, height: size.height * 0.68)
            UIColor(red: 0.20, green: 0.26, blue: 0.32, alpha: 1).setFill()
            UIRectFill(glazing.insetBy(dx: -3, dy: -3))
            UIColor(red: 0.36, green: 0.58, blue: 0.70, alpha: 1).setFill()
            UIRectFill(glazing)
            // Interior showroom glow low down, sky reflection up high.
            UIColor(red: 0.98, green: 0.93, blue: 0.72, alpha: 0.55).setFill()
            UIRectFill(CGRect(x: glazing.minX, y: glazing.midY, width: glazing.width, height: glazing.height / 2))
            UIColor(white: 1, alpha: 0.30).setFill()
            UIRectFill(CGRect(x: glazing.minX, y: glazing.minY, width: glazing.width, height: glazing.height * 0.26))
            UIColor(white: 0.96, alpha: 1).setFill()
            for index in 0...8 {
                let x = glazing.minX + glazing.width * CGFloat(index) / 8
                UIRectFill(CGRect(x: x - 1.6, y: glazing.minY, width: 3.2, height: glazing.height))
            }
            UIRectFill(CGRect(x: glazing.minX, y: glazing.midY - 1.6, width: glazing.width, height: 3.2))
            UIColor(red: 0.78, green: 0.78, blue: 0.76, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: size.height - 9, width: size.width, height: 9))
        }
    }

    static func showroomSign() -> UIImage {
        make("showroom-sign", 256, 44) { size, _ in
            LabInk.brandBlue.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor(white: 1, alpha: 0.18).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.34))
            LabInk.brandYellow.setFill()
            UIRectFill(CGRect(x: 0, y: size.height - 4, width: size.width, height: 4))
            draw("翠浜モータース", in: CGRect(x: 0, y: 4, width: size.width, height: size.height - 10),
                 size: 23, colour: .white)
        }
    }

    static func towerSign() -> UIImage {
        make("tower-sign", 48, 224) { size, _ in
            LabInk.brandRed.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            UIRectFill(CGRect(x: 4, y: 5, width: size.width - 8, height: size.height - 10))
            drawVertical("中古車", in: CGRect(x: 0, y: 14, width: size.width, height: size.height - 28),
                         size: 32, colour: LabInk.brandRed)
        }
    }

    static func pylonPanel() -> UIImage {
        make("pylon", 224, 144) { size, _ in
            UIColor(white: 0.98, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            LabInk.brandRed.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.46))
            draw("中古車", in: CGRect(x: 0, y: 2, width: size.width, height: size.height * 0.44),
                 size: 46, colour: .white)
            draw("軽・SUV 在庫200台", in: CGRect(x: 0, y: size.height * 0.50, width: size.width, height: size.height * 0.26),
                 size: 21, colour: LabInk.brandBlue)
            LabInk.brandYellow.setFill()
            UIRectFill(CGRect(x: 10, y: size.height * 0.80, width: size.width - 20, height: size.height * 0.13))
        }
    }

    static func serviceBay() -> UIImage {
        make("service", 224, 96) { size, _ in
            UIColor(red: 0.87, green: 0.87, blue: 0.85, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            for index in 0..<3 {
                let door = CGRect(
                    x: size.width * (0.06 + CGFloat(index) * 0.31), y: size.height * 0.26,
                    width: size.width * 0.25, height: size.height * 0.68
                )
                UIColor(white: 0.30, alpha: 1).setFill()
                UIRectFill(door.insetBy(dx: -3, dy: -3))
                UIColor(red: 0.42, green: 0.56, blue: 0.72, alpha: 1).setFill()
                UIRectFill(door)
                UIColor(white: 1, alpha: 0.22).setFill()
                var y = door.minY + 4
                while y < door.maxY {
                    UIRectFill(CGRect(x: door.minX, y: y, width: door.width, height: 2))
                    y += 8
                }
            }
            LabInk.roofBlue.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: size.width, height: size.height * 0.16))
        }
    }

    static func prefabOffice() -> UIImage {
        make("prefab", 160, 96) { size, _ in
            UIColor(red: 0.93, green: 0.89, blue: 0.78, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.84, green: 0.79, blue: 0.68, alpha: 1).setFill()
            for index in 0...6 {
                UIRectFill(CGRect(x: 0, y: size.height * CGFloat(index) / 6 - 1, width: size.width, height: 2))
            }
            for x in [size.width * 0.10, size.width * 0.52] {
                let window = CGRect(x: x, y: size.height * 0.30, width: size.width * 0.30, height: size.height * 0.34)
                UIColor(white: 0.30, alpha: 1).setFill()
                UIRectFill(window.insetBy(dx: -2.5, dy: -2.5))
                UIColor(red: 0.44, green: 0.62, blue: 0.72, alpha: 1).setFill()
                UIRectFill(window)
                UIColor(white: 1, alpha: 0.35).setFill()
                UIRectFill(CGRect(x: window.minX, y: window.minY, width: window.width, height: window.height * 0.4))
            }
            UIColor(red: 0.40, green: 0.42, blue: 0.46, alpha: 1).setFill()
            UIRectFill(CGRect(x: size.width * 0.86, y: size.height * 0.40, width: size.width * 0.11, height: size.height * 0.56))
        }
    }

    static func noboriCloth(_ colour: UIColor) -> UIImage {
        make("nobori-\(colour.description)", 44, 104) { size, _ in
            colour.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor.white.setFill()
            UIRectFill(CGRect(x: 3, y: 3, width: size.width - 6, height: size.height - 6))
            colour.setFill()
            UIRectFill(CGRect(x: 6, y: 6, width: size.width - 12, height: size.height - 12))
            drawVertical("展示中", in: CGRect(x: 0, y: 10, width: size.width, height: size.height - 20),
                         size: 19, colour: .white)
        }
    }

    static func vendingFront(_ colour: UIColor) -> UIImage {
        make("vending-\(colour.description)", 64, 112) { size, _ in
            colour.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.96, alpha: 1).setFill()
            UIRectFill(CGRect(x: 5, y: 8, width: size.width - 10, height: size.height * 0.42))
            for row in 0..<2 {
                for column in 0..<3 {
                    UIColor(
                        red: 0.4 + CGFloat(column) * 0.2, green: 0.5, blue: 0.7 - CGFloat(row) * 0.2, alpha: 1
                    ).setFill()
                    UIRectFill(CGRect(
                        x: 9 + CGFloat(column) * (size.width - 18) / 3,
                        y: 12 + CGFloat(row) * (size.height * 0.42 - 8) / 2,
                        width: (size.width - 22) / 3, height: (size.height * 0.42 - 14) / 2
                    ))
                }
            }
            UIColor(white: 0.20, alpha: 1).setFill()
            UIRectFill(CGRect(x: 8, y: size.height * 0.78, width: size.width - 16, height: size.height * 0.14))
        }
    }

    // MARK: Text helpers

    private static func draw(_ text: String, in rect: CGRect, size: CGFloat, colour: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: .heavy),
            .foregroundColor: colour
        ]
        let string = text as NSString
        let measured = string.size(withAttributes: attributes)
        string.draw(
            at: CGPoint(x: rect.midX - measured.width / 2, y: rect.midY - measured.height / 2),
            withAttributes: attributes
        )
    }

    private static func drawVertical(_ text: String, in rect: CGRect, size: CGFloat, colour: UIColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: size, weight: .heavy),
            .foregroundColor: colour
        ]
        let characters = Array(text)
        let step = rect.height / CGFloat(max(1, characters.count))
        for (index, character) in characters.enumerated() {
            let string = String(character) as NSString
            let measured = string.size(withAttributes: attributes)
            string.draw(
                at: CGPoint(
                    x: rect.midX - measured.width / 2,
                    y: rect.minY + step * CGFloat(index) + (step - measured.height) / 2
                ),
                withAttributes: attributes
            )
        }
    }

    private static func make(
        _ key: String, _ width: CGFloat, _ height: CGFloat,
        _ draw: (CGSize, CGContext) -> Void
    ) -> UIImage {
        if let image = cache[key] { return image }
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            draw(size, context.cgContext)
        }
        cache[key] = image
        return image
    }
}
