import UIKit

/// Procedurally drawn, tileable ground textures.
///
/// The terrain is painted rather than tinted: every surface carries broad
/// tonal patches, a warm/cool split and a little grain, so a whole district of
/// one material never flattens into a single flood-filled colour under the
/// orthographic camera.
@MainActor
enum CityGroundArt {
    private static var cache: [String: UIImage] = [:]

    // MARK: - Public surfaces

    static func grassTexture() -> UIImage {
        speckled(
            key: "grass",
            base: UIColor(red: 0.47, green: 0.70, blue: 0.31, alpha: 1),
            speckles: [
                (UIColor(red: 0.55, green: 0.78, blue: 0.30, alpha: 0.30), 70, 2.0...4.6),
                (UIColor(red: 0.33, green: 0.55, blue: 0.20, alpha: 0.26), 62, 2.0...4.8),
                (UIColor(red: 0.82, green: 0.78, blue: 0.36, alpha: 0.14), 22, 2.6...6.0)
            ],
            patches: [
                (UIColor(red: 0.44, green: 0.66, blue: 0.28, alpha: 0.16), 6, 30...78),
                (UIColor(red: 0.62, green: 0.79, blue: 0.36, alpha: 0.13), 5, 22...58)
            ]
        )
    }

    static func parkTexture() -> UIImage {
        speckled(
            key: "park",
            base: UIColor(red: 0.44, green: 0.68, blue: 0.28, alpha: 1),
            speckles: [
                (UIColor(red: 0.56, green: 0.79, blue: 0.34, alpha: 0.32), 74, 1.8...4.0),
                (UIColor(red: 0.28, green: 0.51, blue: 0.20, alpha: 0.28), 62, 1.8...4.2),
                (UIColor(red: 0.92, green: 0.74, blue: 0.30, alpha: 0.14), 18, 1.4...3.0)
            ],
            patches: [
                (UIColor(red: 0.36, green: 0.60, blue: 0.26, alpha: 0.18), 7, 26...66),
                (UIColor(red: 0.58, green: 0.80, blue: 0.36, alpha: 0.14), 5, 20...50)
            ]
        )
    }

    static func sandTexture() -> UIImage {
        speckled(
            key: "sand",
            base: CityPalette.sandLot.color,
            speckles: [
                (UIColor(red: 0.95, green: 0.89, blue: 0.72, alpha: 0.55), 260, 1.2...2.6),
                (UIColor(red: 0.78, green: 0.66, blue: 0.46, alpha: 0.45), 220, 1.2...2.8)
            ],
            patches: [
                (UIColor(red: 0.88, green: 0.79, blue: 0.58, alpha: 0.38), 5, 24...66),
                (UIColor(red: 0.76, green: 0.65, blue: 0.44, alpha: 0.22), 4, 18...46)
            ]
        )
    }

    /// Flat open water. The texture tiles once per cell, so any strong
    /// pattern in it turns into a visible quilt across the bay — the ripples
    /// are deliberately low-contrast and unaligned to the tile edges.
    static func waterTexture() -> UIImage {
        cached("water", size: CGSize(width: 256, height: 256)) { size in
            UIColor(red: 0.16, green: 0.56, blue: 0.76, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = SeededGenerator(seed: 11)
            for _ in 0..<34 {
                UIColor(red: 0.62, green: 0.86, blue: 0.94, alpha: 0.055).setFill()
                let width = 14 + generator.unit() * 44
                let rect = CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: width,
                    height: 1.6
                )
                UIBezierPath(roundedRect: rect, cornerRadius: 0.8).fill()
            }
            for _ in 0..<18 {
                UIColor(red: 0.06, green: 0.38, blue: 0.60, alpha: 0.05).setFill()
                let width = 18 + generator.unit() * 52
                let rect = CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: width,
                    height: 1.8
                )
                UIBezierPath(roundedRect: rect, cornerRadius: 0.9).fill()
            }
        }
    }

    static func plazaTexture() -> UIImage {
        cached("plaza") { size in
            UIColor(red: 0.83, green: 0.77, blue: 0.63, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = SeededGenerator(seed: 23)
            // Individually toned pavers read far better than a flat grid.
            let step = size.width / 4
            for row in 0..<4 {
                for column in 0..<4 {
                    let tone = 0.78 + generator.unit() * 0.16
                    UIColor(red: tone, green: tone - 0.03, blue: tone - 0.10, alpha: 1).setFill()
                    UIRectFill(CGRect(
                        x: CGFloat(column) * step + 1,
                        y: CGFloat(row) * step + 1,
                        width: step - 2,
                        height: step - 2
                    ))
                }
            }
            UIColor(red: 0.60, green: 0.56, blue: 0.48, alpha: 0.55).setFill()
            for index in 0...4 {
                UIRectFill(CGRect(x: CGFloat(index) * step - 1, y: 0, width: 2, height: size.height))
                UIRectFill(CGRect(x: 0, y: CGFloat(index) * step - 1, width: size.width, height: 2))
            }
            for _ in 0..<120 {
                UIColor(white: generator.unit() > 0.5 ? 1 : 0, alpha: 0.05).setFill()
                UIRectFill(CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: 2 + generator.unit() * 4,
                    height: 2 + generator.unit() * 4
                ))
            }
        }
    }

    static func sidewalkTexture() -> UIImage {
        cached("sidewalk") { size in
            UIColor(red: 0.79, green: 0.74, blue: 0.63, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = SeededGenerator(seed: 31)
            let step = size.width / 2
            for row in 0..<2 {
                for column in 0..<2 {
                    let tone = 0.74 + generator.unit() * 0.13
                    UIColor(red: tone, green: tone - 0.03, blue: tone - 0.10, alpha: 1).setFill()
                    UIRectFill(CGRect(
                        x: CGFloat(column) * step + 1.5,
                        y: CGFloat(row) * step + 1.5,
                        width: step - 3,
                        height: step - 3
                    ))
                }
            }
            UIColor(red: 0.58, green: 0.55, blue: 0.48, alpha: 0.45).setFill()
            for index in 0...2 {
                UIRectFill(CGRect(x: CGFloat(index) * step - 1, y: 0, width: 2, height: size.height))
                UIRectFill(CGRect(x: 0, y: CGFloat(index) * step - 1, width: size.width, height: 2))
            }
            for _ in 0..<150 {
                UIColor(white: generator.unit() > 0.5 ? 1 : 0, alpha: 0.045).setFill()
                UIRectFill(CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: 1.6 + generator.unit() * 3.0,
                    height: 1.6 + generator.unit() * 3.0
                ))
            }
        }
    }

    /// Warm-leaning asphalt. Neutral grey tarmac makes a sunlit city look
    /// overcast, so every road keeps a touch of brown in it.
    static func asphaltTexture(brightness: CGFloat) -> UIImage {
        cached(String(format: "asphalt-%.2f", brightness)) { size in
            UIColor(
                red: brightness + 0.02,
                green: brightness,
                blue: brightness - 0.02,
                alpha: 1
            ).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = SeededGenerator(seed: UInt64(brightness * 991) + 7)
            for _ in 0..<8 {
                let tone = brightness + (generator.unit() - 0.4) * 0.09
                UIColor(red: tone + 0.02, green: tone, blue: tone - 0.02, alpha: 0.5).setFill()
                let width = 24 + generator.unit() * 56
                let height = 18 + generator.unit() * 44
                UIBezierPath(ovalIn: CGRect(
                    x: generator.unit() * size.width - width / 2,
                    y: generator.unit() * size.height - height / 2,
                    width: width, height: height
                )).fill()
            }
            for _ in 0..<110 {
                let alpha = 0.035 + generator.unit() * 0.07
                let tone = brightness + (generator.unit() - 0.45) * 0.18
                UIColor(red: tone + 0.015, green: tone, blue: tone - 0.015, alpha: alpha).setFill()
                UIRectFill(CGRect(
                    x: generator.unit() * size.width,
                    y: generator.unit() * size.height,
                    width: 1.4 + generator.unit() * 2.6,
                    height: 1.4 + generator.unit() * 2.6
                ))
            }
        }
    }

    static func gravelTexture() -> UIImage {
        speckled(
            key: "gravel",
            base: CityPalette.gravel.color,
            speckles: [
                (UIColor(red: 0.82, green: 0.76, blue: 0.62, alpha: 0.55), 250, 1.4...3.0),
                (UIColor(red: 0.58, green: 0.51, blue: 0.39, alpha: 0.50), 230, 1.4...3.0)
            ],
            patches: [
                (UIColor(red: 0.70, green: 0.62, blue: 0.47, alpha: 0.36), 5, 20...56)
            ]
        )
    }

    /// Tight, soft darkening right under a mass. The long directional shadow
    /// comes from the shadow map; this only sells the contact point, so it is
    /// deliberately small, dense in the middle and quick to fall off.
    static func contactShadowTexture() -> UIImage {
        let key = "contact-shadow"
        if let image = cache[key] { return image }
        let size = CGSize(width: 128, height: 128)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [
                UIColor(red: 0.10, green: 0.12, blue: 0.24, alpha: 0.42).cgColor,
                UIColor(red: 0.10, green: 0.12, blue: 0.24, alpha: 0.26).cgColor,
                UIColor(red: 0.10, green: 0.12, blue: 0.24, alpha: 0.0).cgColor
            ]
            let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors as CFArray,
                locations: [0, 0.52, 1]
            )!
            context.cgContext.drawRadialGradient(
                gradient,
                startCenter: CGPoint(x: 64, y: 64), startRadius: 6,
                endCenter: CGPoint(x: 64, y: 64), endRadius: 62,
                options: []
            )
        }
        cache[key] = image
        return image
    }

    /// Larger, softer blob used to ground scenery such as street trees.
    static func blobShadowTexture() -> UIImage {
        contactShadowTexture()
    }

    /// White board with a red 「売地」 label and a thin frame.
    static func forSaleSignTexture() -> UIImage {
        cached("for-sale-sign", size: CGSize(width: 256, height: 160)) { size in
            UIColor(white: 0.99, alpha: 1).setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            let border = UIBezierPath(rect: CGRect(x: 6, y: 6, width: size.width - 12, height: size.height - 12))
            border.lineWidth = 6
            CityPalette.brandRed.color.setStroke()
            border.stroke()

            let title = "売地" as NSString
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 74, weight: .heavy),
                .foregroundColor: CityPalette.brandRed.color
            ]
            let titleSize = title.size(withAttributes: titleAttributes)
            title.draw(
                at: CGPoint(x: (size.width - titleSize.width) / 2, y: 18),
                withAttributes: titleAttributes
            )

            let caption = "翠浜不動産" as NSString
            let captionAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 26, weight: .bold),
                .foregroundColor: UIColor(white: 0.25, alpha: 1)
            ]
            let captionSize = caption.size(withAttributes: captionAttributes)
            caption.draw(
                at: CGPoint(x: (size.width - captionSize.width) / 2, y: size.height - 44),
                withAttributes: captionAttributes
            )
        }
    }

    // MARK: - Drawing helpers

    private static func speckled(
        key: String,
        base: UIColor,
        speckles: [(UIColor, Int, ClosedRange<CGFloat>)],
        patches: [(UIColor, Int, ClosedRange<CGFloat>)]
    ) -> UIImage {
        cached(key, size: CGSize(width: 192, height: 192)) { size in
            base.setFill()
            UIRectFill(CGRect(origin: .zero, size: size))
            var generator = SeededGenerator(seed: UInt64(key.utf8.reduce(5, { $0 &* 31 &+ UInt64($1) })))
            for (color, count, sizes) in patches {
                color.setFill()
                for _ in 0..<count {
                    let width = sizes.lowerBound + generator.unit() * (sizes.upperBound - sizes.lowerBound)
                    let height = width * (0.6 + generator.unit() * 0.6)
                    UIBezierPath(ovalIn: CGRect(
                        x: generator.unit() * size.width - width / 2,
                        y: generator.unit() * size.height - height / 2,
                        width: width,
                        height: height
                    )).fill()
                }
            }
            for (color, count, sizes) in speckles {
                color.setFill()
                for _ in 0..<count {
                    let side = sizes.lowerBound + generator.unit() * (sizes.upperBound - sizes.lowerBound)
                    UIRectFill(CGRect(
                        x: generator.unit() * size.width,
                        y: generator.unit() * size.height,
                        width: side,
                        height: side
                    ))
                }
            }
        }
    }

    private static func cached(
        _ key: String,
        size: CGSize = CGSize(width: 128, height: 128),
        draw: (CGSize) -> Void
    ) -> UIImage {
        if let image = cache[key] { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(size)
        }
        cache[key] = image
        return image
    }

    /// Deterministic pseudo-random stream so textures never shimmer between
    /// launches.
    struct SeededGenerator {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed &+ 0x9E37_79B9_7F4A_7C15
        }

        mutating func unit() -> CGFloat {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let value = (state >> 33) % 100_000
            return CGFloat(value) / 100_000
        }
    }
}
