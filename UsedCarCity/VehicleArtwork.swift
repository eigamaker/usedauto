import CoreGraphics
import Foundation

/// Side elevations in a 1,000-unit drawing space. Dimensions are independent
/// of sale price and condition so a car keeps its identity through the workshop.
struct VehicleDesign {
    enum Body { case tall, hatch, saloon, touring, van, cab, pickup, coupe, fastback, classic, exotic }
    var body: Body
    var height, belt, frontAxle, rearAxle, tire, cowl, roofStart, roofEnd, backlight: CGFloat
    var paint: Int
    var spokes, lights: Int

    // Height and belt are measured from the pavement. All other positions
    // are measured horizontally from the front bumper, except tire radius.
    private init(_ body: Body, _ height: CGFloat, _ belt: CGFloat, _ front: CGFloat, _ rear: CGFloat,
                 _ tire: CGFloat, _ cowl: CGFloat, _ start: CGFloat, _ end: CGFloat, _ glass: CGFloat,
                 _ paint: Int, _ spokes: Int, _ lights: Int) {
        self.body = body
        self.height = height
        self.belt = belt
        frontAxle = front
        rearAxle = rear
        self.tire = tire
        self.cowl = cowl
        roofStart = start
        roofEnd = end
        backlight = glass
        self.paint = paint
        self.spokes = spokes
        self.lights = lights
    }

    private static let originals: [String: VehicleDesign] = [
        //                       body       H   belt axles   R  cowl  roof    glass  paint  rim  lamps
        "aoba-pico":          .init(.tall,  466, 267, 174, 862, 82, 214, 369, 868, 967, 0xdba53e,  6, 0),
        "hoshi-minto":        .init(.tall,  505, 276, 163, 874, 83, 185, 312, 910, 973, 0x80ad9c,  8, 1),
        "aoba-basic":         .init(.hatch, 414, 244, 180, 834, 78, 258, 432, 793, 947, 0xc5bba4,  5, 0),
        "aoba-pico2":         .init(.tall,  482, 272, 169, 867, 84, 204, 352, 886, 964, 0x477687,  7, 2),
        "aoba-pico-e":        .init(.tall,  453, 265, 160, 859, 88, 210, 378, 843, 948, 0x9bcac5,  5, 3),
        "aoba-pico3":         .init(.tall,  493, 289, 157, 883, 86, 175, 322, 905, 972, 0xdc7c48,  6, 3),
        "aoba-picoev":        .init(.tall,  467, 270, 158, 878, 89, 160, 335, 860, 956, 0xdde2dd, 10, 3),

        "koyo-lino":          .init(.hatch, 386, 231, 192, 826, 78, 257, 463, 811, 936, 0x6997b9,  7, 1),
        "seika-comet":        .init(.hatch, 368, 232, 204, 825, 81, 291, 501, 768, 938, 0xcb4638,  5, 2),
        "hinode-value":       .init(.hatch, 392, 236, 188, 843, 76, 240, 446, 801, 961, 0xc2c8ca,  6, 0),
        "aoba-basicneo":      .init(.tall,  401, 243, 189, 849, 77, 249, 401, 870, 969, 0x93a893,  8, 1),
        "koyo-linox":         .init(.touring,397,247, 191, 827, 85, 273, 455, 832, 947, 0xd99343,  5, 2),
        "voltra-ion":         .init(.hatch, 379, 241, 173, 843, 89, 235, 472, 725, 917, 0x659ba3, 10, 3),
        "aoba-sprint70":      .init(.classic,355,204, 198, 796, 79, 336, 457, 690, 856, 0xc19a5d,  8, 0),
        "koyo-linog":         .init(.hatch, 372, 238, 197, 838, 83, 263, 483, 789, 958, 0x639279,  6, 3),
        "seika-comet2":       .init(.hatch, 357, 226, 193, 831, 84, 302, 493, 762, 920, 0xb63332, 10, 3),

        "seika-regal":        .init(.saloon,313,197, 195, 787, 72, 293, 492, 683, 857, 0xb8c0cb,  7, 2),
        "hinode-salon":       .init(.saloon,311,192, 182, 774, 70, 315, 481, 709, 844, 0x343f5c, 10, 1),
        "voltra-aurex":       .init(.fastback,300,193,164,801, 76, 264, 489, 632, 912, 0xe0e1da,  5, 3),
        "rossa-luce":         .init(.saloon,294,188, 170, 791, 73, 351, 532, 668, 872, 0x713741,  8, 2),
        "rossa-luce2":        .init(.fastback,288,190,163,798, 77, 329, 508, 654, 916, 0x39646a, 10, 3),

        "hinode-familia":     .init(.van,   392, 222, 196, 808, 71, 179, 357, 899, 962, 0x82a2bb,  6, 1),
        "yamato-grandia":     .init(.van,   406, 236, 193, 797, 74, 170, 349, 918, 974, 0xe3ddcd, 10, 2),
        "hinode-familia2":    .init(.van,   401, 230, 187, 821, 74, 165, 381, 882, 945, 0x52677b,  8, 2),
        "hinode-civia-e":     .init(.van,   382, 227, 164, 825, 79, 141, 366, 845, 946, 0x287d81,  5, 3),
        "nord-arctic":        .init(.van,   398, 218, 178, 807, 76, 203, 344, 925, 977, 0x71877e,  7, 1),
        "koyo-worka":         .init(.van,   434, 245, 138, 816, 71,  78, 231, 937, 978, 0xd1cfbf,  6, 0),
        "hinode-familia3":    .init(.van,   395, 235, 185, 804, 77, 190, 389, 897, 958, 0x884b4e, 10, 3),
        "koyo-worka2":        .init(.van,   443, 252, 151, 805, 74, 100, 247, 928, 976, 0xa9b2b8,  5, 1),
        "hinode-familiaev":   .init(.van,   383, 220, 159, 835, 78, 130, 340, 833, 930, 0x638d9e,  7, 3),

        "hokuto-ridge":       .init(.touring,408,254,185, 815, 91, 303, 430, 875, 965, 0xb85b2a,  6, 0),
        "seika-terra":        .init(.touring,358,227,199, 789, 82, 296, 472, 766, 935, 0x355a86,  5, 2),
        "hokuto-ridgex":      .init(.touring,421,259,171, 831, 94, 291, 406, 906, 973, 0x5e704e,  8, 1),
        "seika-terra-e1":     .init(.touring,345,224,181, 806, 86, 275, 477, 731, 910, 0x81a2ac,  7, 3),
        "nord-velar":         .init(.touring,374,235,179, 803, 87, 326, 469, 854, 951, 0x3e6061, 10, 1),
        "hokuto-ridgez":      .init(.touring,406,255,169, 827, 96, 278, 400, 860, 965, 0xb3976f,  5, 3),
        "nord-velar2":        .init(.touring,366,240,175, 812, 89, 309, 461, 821, 942, 0x676976,  8, 3),
        "seika-terrae":       .init(.touring,339,221,184, 820, 88, 280, 462, 754, 916, 0x997f68,  6, 3),

        "rossa-toro":         .init(.pickup,351,223,178, 771, 79, 303, 424, 615, 657, 0x823e32,  8, 2),
        "hokuto-trail":       .init(.pickup,362,220,166, 781, 82, 290, 409, 578, 619, 0x536a52,  6, 1),
        "yamato-ranger":      .init(.pickup,342,214,176, 762, 77, 295, 413, 563, 607, 0xa9afb5,  5, 2),
        "hokuto-trailx":      .init(.pickup,367,230,158, 791, 86, 301, 427, 603, 640, 0x354956,  8, 2),
        "yamato-porter":      .init(.cab,   454,243, 142, 811, 71,  53, 195, 391, 422, 0xe3e0d6,  5, 0),
        "yamato-porter2":     .init(.cab,   435,250, 149, 818, 74,  79, 211, 410, 443, 0xc7d5db,  6, 1),
        "hokuto-trailclassic":.init(.pickup,370,213,189, 755, 81, 338, 431, 535, 566, 0x659a8c,  6, 0),
        "yamato-ranger2":     .init(.pickup,355,224,165, 791, 81, 281, 416, 591, 638, 0x385b6d, 10, 3),
        "hokuto-trailpro":    .init(.pickup,381,241,168, 795, 89, 310, 423, 613, 652, 0xb57534,  7, 1),
        "yamato-porter3":     .init(.cab,   462,254, 135, 824, 75,  64, 184, 406, 435, 0x90b1b6,  7, 3),

        "rossa-stella":       .init(.exotic,246,158,184, 798, 77, 242, 491, 605, 866, 0xd92e27,  5, 2),
        "voltra-aurexs":      .init(.exotic,259,171,168, 804, 79, 225, 464, 653, 895, 0x576886,  7, 3),
        "aoba-razor-s13":     .init(.coupe, 286,178, 213, 791, 69, 340, 492, 652, 811, 0x87a9a2,  5, 1),
        "aoba-razor-s15":     .init(.coupe, 279,181, 207, 802, 74, 346, 513, 647, 839, 0x405475,  6, 2),
        "yamato-aero-gt":     .init(.coupe, 293,190, 194, 799, 76, 345, 501, 684, 840, 0x2b5091,  7, 1),
        "yamato-aero-z":      .init(.fastback,278,180,178,808, 77, 396, 568, 654, 901, 0xd56a2b,  5, 2),
        "seika-comet-r":      .init(.hatch, 338,220, 208, 815, 84, 309, 498, 730, 923, 0xb5312c,  6, 2),
        "hokuto-ridge-rs":    .init(.coupe, 299,196, 187, 783, 78, 327, 479, 711, 836, 0x345176, 10, 2),
        "yamato-falconrs":    .init(.classic,302,187,198,775, 72, 373, 507, 664, 828, 0xaab3b7,  8, 0),
        "rossa-stellagt":     .init(.exotic,252,167,196, 768, 74, 287, 518, 643, 821, 0xb62c25,  5, 0),
        "yamato-falcon-s20":  .init(.classic,316,185,191,771, 71, 356, 473, 693, 822, 0xf1e2c1,  6, 0),
        "aoba-razor-r":       .init(.fastback,282,185,196,806, 78, 342, 527, 657, 878, 0xbd3736,  5, 3),
        "yamato-aero-n":      .init(.fastback,266,172,175,821, 79, 358, 530, 666, 919, 0xd7af43, 10, 3),
        "seika-comet-rs":     .init(.hatch, 325,218, 211, 810, 85, 318, 510, 751, 907, 0x334b65,  7, 3),
        "hokuto-ridge-s":     .init(.coupe, 281,184, 178, 814, 79, 341, 530, 680, 860, 0xced1d4,  6, 3)
    ]

    private static let annualFamilies = [
        "PICO":"aoba-pico", "BASIC":"aoba-basicneo", "MINTO":"hoshi-minto",
        "LINO":"koyo-lino", "WORKA":"koyo-worka", "COMET":"seika-comet", "TERRA":"seika-terra",
        "REGAL":"seika-regal", "FAMILIA":"hinode-familia", "SALON":"hinode-salon",
        "RIDGE":"hokuto-ridge", "TRAIL":"hokuto-trail", "GRANDIA":"yamato-grandia", "RANGER":"yamato-ranger",
        "VELAR":"nord-velar", "ARCTIC":"nord-arctic",
        "AUREX":"voltra-aurex", "ION":"voltra-ion", "LUCE":"rossa-luce", "STELLA":"rossa-stella"
    ]

    // Several annual series have no previous generation in this body class.
    private static let newLines: [String: VehicleDesign] = [
        "LUMI":   .init(.hatch, 390, 230, 172, 838, 78, 245, 433, 768, 935, 0x669293, 7, 2),
        "CIVIA":  .init(.hatch, 371, 225, 184, 813, 83, 261, 486, 731, 920, 0x448b90, 6, 3),
        "PORTER": .init(.saloon,325, 196, 194, 777, 72, 289, 454, 719, 862, 0x8d978f, 5, 1),
        "FJORD":  .init(.pickup,379, 235, 161, 789, 87, 295, 408, 593, 638, 0x40505c, 8, 1),
        "VOLT":   .init(.touring,363,234, 179, 821, 88, 252, 457, 777, 929, 0xb6c0bf, 7, 3)
    ]

    static func resolve(_ id: String, category: VehicleCategory) -> Self {
        if let design = originals[id] { return design }
        if id.hasPrefix("annual-"), let model = VehicleCatalog.entry(id: id),
           let family = model.modelName.split(separator: " ").first,
           var d = newLines[String(family)] ?? annualFamilies[String(family)].flatMap({ originals[$0] }),
           let year = Int(id.suffix(4)) {
            // New generations extend wheelbase, change rake, D-pillar, lamps and alloy design.
            let i = year - 2026
            let phase = CGFloat(i) - 4.5
            d.frontAxle -= phase * 2
            d.rearAxle += phase * 2
            d.cowl += CGFloat(i % 3 - 1) * 14
            d.height -= phase * 2
            d.roofStart += phase * 4
            d.roofEnd -= phase * 5
            d.backlight -= CGFloat(i % 4) * 8
            d.belt += phase * 1.5
            d.lights = i >= 6 ? 3 : (i + 1) % 4
            d.spokes = [5, 8, 6, 10, 7][i % 5]
            return d
        }
        // The founding screen offers categories before an individual car is allocated.
        let representative: String = switch category {
        case .kei: "aoba-pico"
        case .compact: "seika-comet"
        case .suv: "hokuto-ridge"
        case .minivan: "yamato-grandia"
        case .pickup: "hokuto-trail"
        case .sports: "yamato-aero-gt"
        case .sedan: "seika-regal"
        }
        return originals[representative]!
    }
}

/// Only visible cosmetic condition is drawn. Undiagnosed mechanical issues
/// must not be revealed by the artwork.
struct VehicleFinish {
    var state: VehicleProductState = .stock
    var exterior = 90
    var grade: SpecialtyProductGrade?

    init() {}
    init(_ car: InventoryBatch) {
        state = car.productState
        grade = car.productGrade
        exterior = car.condition.exterior
    }
    init(kind: WorkshopProjectKind, grade: SpecialtyProductGrade?, condition: VehicleConditionProfile) {
        state = kind.productState ?? .stock
        exterior = condition.exterior
        self.grade = grade
    }
    init(exterior: Int) { self.exterior = exterior }
}

private let ink = 0x142435
private let white = 0xfff9eb

private func mix(_ a: Int, _ b: Int, _ amount: CGFloat) -> Int {
    var color = 0
    for shift in [16, 8, 0] {
        let left = (a >> shift) & 255
        let right = (b >> shift) & 255
        color |= Int(CGFloat(left) + CGFloat(right - left) * amount) << shift
    }
    return color
}

private func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

private extension CGMutablePath {
    func move(_ x: CGFloat, _ y: CGFloat) { move(to: .init(x: x, y: y)) }
    func line(_ x: CGFloat, _ y: CGFloat) { addLine(to: .init(x: x, y: y)) }
    func curve(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
        addCurve(to: .init(x: x, y: y), control1: .init(x: x1, y: y1), control2: .init(x: x2, y: y2))
    }
}

struct VehicleArtwork {
    let d: VehicleDesign
    let finish: VehicleFinish
    let paint: Int
    let c: CGContext
    let bottom: CGFloat = 540

    init(_ context: CGContext, design: VehicleDesign, finish: VehicleFinish, vehicleID: UUID?) {
        c = context
        d = design
        self.finish = finish
        let colors = [design.paint, 0x477591, 0xbb5739, 0x57877d, 0xd0c6ac, 0x484e64, 0xd19a3f, 0x823d48]
        let base = vehicleID.map { colors[Int($0.uuid.0) % colors.count] } ?? design.paint
        paint = mix(base, 0x938776, finish.state == .stock ? min(0.5, max(0, CGFloat(85 - finish.exterior) / 75)) : 0)
    }

    private var state: VehicleProductState { finish.state }
    private var trim: Int { finish.grade?.rank ?? 0 }
    private var truck: Bool { d.body == .pickup || d.body == .cab }
    private var lowered: Bool { [.sportStreet, .sportCircuit, .sportDrift].contains(state) }
    private var rugged: Bool { [.touring, .pickup].contains(d.body) || state == .outdoor }
    private var stance: CGFloat { lowered ? 15 : (state == .outdoor ? -14 : 0) }
    private var top: CGFloat { bottom - d.height * 1.08 + stance }
    private var belt: CGFloat { bottom - d.belt * 1.08 + stance }
    private var sill: CGFloat { bottom - (rugged ? 61 : 39) + stance }
    private var r: CGFloat { d.tire * (state == .outdoor ? 1.26 : 1.15) }
    private var axle: CGFloat { bottom - r }
    private var shadow: Int { mix(paint, ink, 0.58) }
    private var bright: Int { mix(paint, white, state == .stock ? 0.32 : 0.57) }

    private func stroke(_ p: CGPath, _ color: Int, _ width: CGFloat, _ alpha: CGFloat = 1) {
        c.addPath(p)
        c.setStrokeColor(rgb(color, alpha))
        c.setLineWidth(width)
        c.strokePath()
    }

    private func fill(_ p: CGPath, _ color: Int, _ border: CGFloat = 0, _ alpha: CGFloat = 1) {
        c.addPath(p)
        c.setFillColor(rgb(color, alpha))
        c.fillPath()
        if border > 0 { stroke(p, ink, border) }
    }

    private func clip(_ p: CGPath, _ contents: () -> Void) {
        c.saveGState()
        c.addPath(p)
        c.clip()
        contents()
        c.restoreGState()
    }

    private func gradient(_ p: CGPath, _ colors: [Int], _ start: CGFloat, _ end: CGFloat) {
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: colors.map { rgb($0) } as CFArray, locations: nil)!
        clip(p) {
            c.drawLinearGradient(gradient, start: .init(x: 0, y: start), end: .init(x: 0, y: end),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    private func poly(_ points: [CGFloat]) -> CGMutablePath {
        let p = CGMutablePath()
        p.move(points[0], points[1])
        for i in stride(from: 2, to: points.count, by: 2) { p.line(points[i], points[i+1]) }
        return p
    }
    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat = 0) -> CGPath {
        CGPath(roundedRect: .init(x: x, y: y, width: w, height: h), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    private func disk(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: .init(x: x-radius, y: y-radius, width: radius*2, height: radius*2), transform: nil)
    }

    func draw(in size: CGSize, comparing: VehicleProductState? = nil) {
        let margin: CGFloat = switch comparing ?? state {
        case .camper, .kitchenCar: 135
        case .workCargo, .outdoor, .mobileSales: 111
        default: 30
        }
        let roofHeight = comparing == nil ? bottom - top : d.height * 1.08 + (comparing == .outdoor ? 14 : 0)
        let scale = min(size.width / 1040, size.height / (roofHeight + margin + 20))
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: size.width / 2 - scale * 500, y: size.height - scale * (bottom + 18))
        c.scaleBy(x: scale, y: scale)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        ground()
        fill(box(65, sill-45, 878, 53, 11), ink)
        let body = outline()
        gradient(body,[bright,paint,paint,lowerPaint],belt,sill)
        clip(body) {
            bodywork()
            glazing()
            lamps()
            wear()
            livery()
            for x in [d.frontAxle, d.rearAxle] {
                fender(x)
            }
            texture()
        }
        stroke(body,ink,10)
        for x in [d.frontAxle, d.rearAxle] { wheel(x) }
        roofTrim()
        mirror()
        equipment()
    }

    private func outline() -> CGPath {
        let p = CGMutablePath()
        let boxy = [.cab, .van, .tall, .pickup, .classic].contains(d.body)
        let end = d.backlight
        p.move(16, sill-11)
        p.line(5, sill-30)
        p.line(8, hood+48)
        p.line(16, hood+21)
        p.curve(22, hood-9, d.cowl * 0.65, belt+1, d.cowl, belt-4)
        p.curve(d.cowl+32, belt-21, d.roofStart-65, top+13, d.roofStart, top+6)
        p.curve(d.roofStart+49, top-2, d.roofEnd-52, top-3, d.roofEnd, top+5)
        if boxy {
            p.curve(d.roofEnd+35, top+11, end-12, belt-65, end, belt-18)
        } else {
            p.curve(d.roofEnd+61, top+15, end-58, belt-38, end, belt-18)
        }
        if truck {
            p.line(end+7, belt+1)
            p.line(987, belt+1)
            p.line(987, axle+10)
        } else {
            p.curve(end+14, belt-12, 981, belt-23, 986, belt-6)
            p.line(991, axle-22)
            p.line(996, axle-11)
            p.line(991, axle+8)
        }
        p.line(973, sill-16)
        p.line(886, sill)
        p.line(94, sill)
        p.closeSubpath()
        return p
    }

    // A single warm key light from above the hood. Hard-edged shapes carry
    // the volume even at the small size used by inventory cards.
    private var sunlight: Int { mix(paint, 0xffedc1, 0.64) }
    private var lowerPaint: Int { mix(paint, 0x281933, 0.36) }
    private var pillar: CGFloat { (d.roofStart + d.roofEnd) / 2 - (d.body == .van ? 80 : 12) }
    private var hood: CGFloat { min(belt + 53, axle - r + 12) }

    // Taper an ink or light stroke by bringing two curves back to the same tip.
    private func sweep(_ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat,
                       _ end: CGFloat, _ ey: CGFloat, _ weight: CGFloat, _ tint: Int, _ opacity: CGFloat = 1) {
        let path = CGMutablePath()
        path.move(x,y)
        path.addQuadCurve(to: .init(x: end, y: ey), control: .init(x: cx, y: cy))
        path.addQuadCurve(to: .init(x: x, y: y), control: .init(x: cx, y: cy + weight*2))
        fill(path,tint,0,opacity)
    }

    // Reuse a fixed paper grain across all cars, anchored to the drawing so
    // opening the quote or repainting a view never changes the texture.
    private static let paper: CGImage? = {
        let side = 192
        var seed: UInt32 = 731
        var pixels = [UInt8](repeating: 0, count: side*side)
        for i in pixels.indices {
            seed = seed &* 1664525 &+ 1013904223
            pixels[i] = UInt8(seed >> 24)
        }
        guard let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: side,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: data,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }()

    private func texture() {
        guard let paper = Self.paper, abs(c.ctm.a) > 0.4 else { return }
        c.saveGState()
        c.setBlendMode(.softLight)
        c.setAlpha(0.14)
        c.draw(paper, in: CGRect(x: 0, y: 0, width: 350, height: 350), byTiling: true)
        c.restoreGState()
    }

    private func ground() {
        for i in 0...5 {
            let inset = CGFloat(i)*14
            let bounds = CGRect(x: 10+inset, y: bottom-38+inset*0.19, width: 1000-2*inset, height: 54-inset*0.32)
            fill(CGPath(ellipseIn: bounds, transform: nil),ink,0,0.082)
        }
        for x in [d.frontAxle, d.rearAxle] {
            let contact = CGRect(x: x-r, y: bottom-10, width: r*2.2, height: 18)
            fill(CGPath(ellipseIn: contact,transform:nil),0x171528,0,0.57)
        }
    }

    private func bodywork() {
        let y = belt, s = sill
        let start = max(d.frontAxle+r+14,d.cowl)
        let end = min(d.rearAxle-r*0.44,d.backlight-12)
        let join = min(pillar,end-65)
        let coupe = [.classic,.exotic,.coupe,.cab].contains(d.body)
        let span = s-y
        // The reflected ground wraps up around the rear haunch.
        let shade = CGMutablePath()
        shade.move(0,s-61)
        shade.curve(238,s-35,430,s-span*0.23,668,s-span*0.48)
        shade.curve(798,s-span*0.61,935,y+62,1000,y+29)
        shade.line(1010,s+1)
        shade.line(0,s+1)
        gradient(shade,[mix(paint,lowerPaint,0.52),lowerPaint,shadow],y+40,s)
        fill(poly([892,top,1007,top,1006,s+15,849,s,959,s-66,967,y+16]),ink,0,0.21)
        // Rounded shoulder, bonnet and the warm lip above the glass.
        let facet = CGMutablePath()
        facet.move(-8,hood+40)
        facet.curve(185,y-3,540,y+62,1002,y+2)
        facet.line(1004,top-10)
        facet.line(-8,top-10)
        gradient(facet,[sunlight,bright,paint,bright],top,y+34)
        sweep(14,hood+19,94,y-20,d.cowl+29,y-3,15,white,0.94)
        sweep(d.cowl-4,y-1,d.roofStart-53,top-59,d.roofEnd,top+6,18,white,0.80)
        sweep(65,hood+4,296,y+7,704,y+11,11,white,0.68)
        sweep(537,y+15,786,y+12,968,y-5,8,sunlight)
        sweep(55,hood+26,423,y+55,951,y+15,6,shadow,0.8)
        // Sunlit panel reflections have a bent edge at the shoulder crease.
        let glint = start + (end-start)*0.36
        fill(poly([glint-49,y+4,glint+29,y+4,glint+7,y+51,glint-107,s-47,
                   glint-151,s-41,glint-71,y+51]),white,0,0.14)
        sweep(start-28,s-37,join+35,s-59,d.rearAxle+8,y+58,13,sunlight,0.64)
        sweep(start-22,s-25,join,s-31,d.rearAxle-4,s-72,17,shadow,0.64)
        if d.body == .exotic {
            fill(poly([476,s-22,685,y+14,659,s-25,476,s-22]),ink,5)
            fill(poly([491,s-23,675,y+23,591,s-28]),0x364051)
            sweep(417,s-19,614,y+34,709,y+7,8,sunlight)
        }
        let shut = CGMutablePath()
        shut.move(d.cowl+16,y-3)
        shut.curve(start+12,y+35,start-4,s-44,start+19,s-28)
        shut.curve(join,s-25,end-57,s-30,end-35,s-34)
        shut.curve(end-20,s-68,end-1,y+64,end,y-4)
        stroke(shut,shadow,3.6)
        if !coupe {
            stroke(poly([join,y-9,join-6,s-29]),shadow,4)
            stroke(poly([join+5,y+8,join,s-40]),sunlight,3,0.6)
        }
        let clearance = max(0,axle-y-40)
        let arch = r + (rugged ? 32 : 19)
        let limit = d.rearAxle - sqrt(max(0,arch*arch-clearance*clearance)) - 60
        let handle = d.body == .exotic ? 514 : min(end-67,limit)
        for x in (coupe ? [handle] : [join-66,handle]) {
            let h = y+21-(x-320)*0.025
            fill(box(x-4,h-4,60,24,12),shadow,0,0.48)
            fill(box(x,h,50,12,6),shadow,3)
            stroke(poly([x+5,h+2,x+42,h+1]),white,5)
        }
        if truck {
            let x = d.backlight+12
            fill(box(x,y,1000-x,17),ink)
            stroke(poly([x,y,x,s]),ink,7)
            stroke(poly([x+7,y+19,981,y+19]),sunlight,5)
            if d.body == .cab {
                fill(box(x+7,y+18,990-x,s-y-56),bright,4)
                for i in 1...3 {
                    let at = y+CGFloat(i)*28
                    stroke(poly([x+9,at,966,at]),shadow,5)
                    stroke(poly([x+9,at+6,966,at+6]),white,3)
                }
                for t in [x+23,722,955] { fill(box(t,y+12,14,s-y-44,3),paint,4) }
            }
        } else if d.body == .van {
            fill(box(end+8,y+14,904-end,12,6),shadow,3)
            stroke(poly([end+12,y+23,898,y+23]),bright,3)
        } else if y+68 < axle-r && d.body != .tall {
            fill(box(d.rearAxle+7,y+19,54,41,10),paint,4)
            sweep(d.rearAxle+9,y+24,d.rearAxle+36,y+18,d.rearAxle+60,y+23,5,sunlight)
        }
        let lip: CGFloat = rugged ? 37 : 19
        fill(poly([0,s-47,98,s-36,312,s-lip,754,s-lip-8,1000,s-55,1000,s+4,0,s+4]),ink)
        sweep(254,s-lip+2,515,s-lip-6,796,s-lip-14,6,sunlight)
        if rugged {
            fill(box(290,s-24,415,19,8),0x62717a,5)
            stroke(poly([307,s-19,664,s-19]),0xc2d4d3,5)
        } else if d.body == .classic {
            stroke(poly([10,s-67,994,s-67]),ink,11)
            stroke(poly([10,s-69,994,s-69]),white,5)
        }
    }

    private func glazing() {
        let a = d.cowl+18, b = d.roofStart+7, e = d.roofEnd-9
        let h = top+23, y = belt-12
        let z = min(d.backlight-19,e+(d.backlight-e)*0.8)
        let glass = CGMutablePath()
        glass.move(a,y)
        glass.curve(a+32,y-29,b-45,h+4,b,h)
        glass.curve(b+38,h-4,e-34,h-6,e,h)
        glass.curve(e+28,h+3,z-26,y-37,z,y-15)
        glass.closeSubpath()
        stroke(glass,shadow,17)
        gradient(glass,[0x24344a,0x3d6477,0x80bbc0],h,y)
        clip(glass) {
            let horizon = CGMutablePath()
            horizon.move(a,y-11)
            horizon.curve(pillar-81,y-41,pillar+100,h+37,z,h+13)
            horizon.line(z,y+6)
            horizon.line(a,y+6)
            fill(horizon,0x152337,0,0.48)
            let frontSeat = [.coupe,.classic,.exotic].contains(d.body) ? pillar+29 : pillar-62
            for x in (truck ? [frontSeat] : [frontSeat,pillar+135]) {
                let sy = y-(y-h)*0.46
                fill(box(x,sy,40,38,12),ink,0,0.88)
                fill(poly([x-18,y,x-5,sy+26,x+34,sy+26,x+56,y]),ink)
                sweep(x+3,sy+18,x+2,sy-7,x+32,sy+1,6,0x688890)
            }
            stroke(poly([a+20,y-6,a+51,y-28,a+79,y-8]),ink,11)
            // Long sky reflections across the panes, interrupted by the pillars.
            for x in [b+23, e-70] {
                let dx = min((y-h)*0.61,115)
                fill(poly([x,h-8,x+67,h-8,x-dx+30,y+4,x-dx-39,y+4]),0xe7fcf2,0,0.29)
                stroke(poly([x+81,h,x-dx+54,y]),0xfff3d6,7,0.42)
            }
            if ![.exotic,.cab].contains(d.body) {
                let mid = [.coupe,.classic].contains(d.body) ? e-14 : pillar
                fill(poly([mid+3,h-10,mid+33,h-10,mid+10,y+5,mid-12,y+5]),ink)
                stroke(poly([mid+8,h,mid-6,y]),0x496776,4)
                if [.touring,.van,.tall,.hatch].contains(d.body) {
                    let split = (mid+z)/2+30
                    stroke(poly([split-21,h-5,split,y+5]),ink,18)
                    stroke(poly([split-18,h,split+4,y]),0x435766,4)
                }
            }
            sweep(a,y+8,b-23,h-65,z,h,32,ink,0.56)
            stroke(glass,ink,22,0.37)
        }
        stroke(glass,ink,9)
        stroke(poly([a+4,y+8,z,y-7]),sunlight,5)
        sweep(a+47,y+5,a+173,y+1,z,y-11,5,white)
    }

    private func mirror() {
        let a = d.cowl+18, y = belt-12
        // Cast shadow, stalk and painted mirror cap.
        let x = a+35
        fill(poly([x-6,y+4,x+42,y+2,x+66,y+29,x+41,y+33]),shadow,0,0.69)
        stroke(poly([x+22,y+8,x,y-12]),ink,14)
        let mirror = CGMutablePath()
        mirror.move(x-29,y-11)
        mirror.curve(x-29,y-47,x+24,y-47,x+32,y-26)
        mirror.line(x+27,y-10)
        mirror.curve(x+11,y-4,x-23,y-2,x-29,y-11)
        gradient(mirror,[sunlight,paint,shadow],y-38,y-7)
        stroke(mirror,ink,7)
        sweep(x-22,y-19,x-13,y-38,x+19,y-30,6,white)
    }

    private func fender(_ x: CGFloat) {
        let arch: CGFloat = r + (rugged ? 31 : 18)
        let y = axle
        let cap = disk(x,y,arch)
        stroke(cap,shadow,13,0.52)
        stroke(cap,sunlight,6,0.87)
        gradient(cap,rugged ? [0x61727b,0x223142,ink] : [bright,lowerPaint,shadow],y-arch,y+8)
        stroke(cap,ink,rugged ? 6 : 4)
        let shine = CGMutablePath()
        shine.move(x-arch,y+10)
        shine.curve(x-arch-9,y-arch*0.71,x-arch*0.27,y-arch-31,x+arch*0.58,y-arch*0.83)
        shine.curve(x-arch*0.21,y-arch-20,x-arch+9,y-arch*0.63,x-arch,y+10)
        fill(shine,rugged ? 0x9cb3b8 : white)
        if rugged {
            for angle in [-2.8,-2.15,-1.57,-1.0,-0.34] as [CGFloat] {
                fill(disk(x+cos(angle)*(arch-11),y+sin(angle)*(arch-11),3.2),0xb6bcb5,2)
            }
        }
        fill(disk(x,y,r+9),0x101421,5)
    }

    private func wheel(_ x: CGFloat) {
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x:x, y:axle)
        let radius = r * (lowered ? 0.78 : rugged ? 0.58 : 0.67)
        let metal = state == .sportDrift ? 0xedb95c : (lowered || rugged ? 0x95a5ac : 0xe4e6db)
        let bevel = mix(metal,0x273048,0.55)
        gradient(disk(0,0,r),[0x151727,0x3c4250,0x1c2432,0x111424],-r,r)
        stroke(disk(0,0,r),0x101322,6)
        stroke(disk(0,0,r-10),0x879298,3,0.3)
        let path = CGMutablePath()
        path.addArc(center:.zero,radius:r-9,startAngle:-2.98,endAngle:-1.74,clockwise:false)
        stroke(path,0x8a989e,5,0.56)
        if rugged {
            c.saveGState()
            for _ in 0..<28 {
                fill(box(-7,-r-3,14,13,3),ink)
                stroke(poly([-5,-r+1,2,-r+6]),0x48515e,3)
                c.rotate(by:.pi/14)
            }
            c.restoreGState()
        }
        // The barrel returns the light at its lower edge. Spoke faces carry
        // a second, cooler facet so their bevel reads without thin outlines.
        gradient(disk(0,0,radius),[white,bevel,metal,white],-radius,radius)
        stroke(disk(0,0,radius),ink,4)
        fill(disk(0,0,radius-7),0x111825)
        let rotor = radius*0.72
        gradient(disk(0,0,rotor),[0x283447,0x859098],-rotor,rotor)
        stroke(disk(0,0,rotor-5),0x2e3948,3)
        if lowered || [.coupe,.exotic].contains(d.body) {
            fill(box(radius*0.43,-19,17,36,6),0xf45830,3)
        }
        let count = lowered ? 5+trim : d.spokes
        let vintage = !lowered && d.lights == 0 && [.tall,.classic,.hatch,.cab].contains(d.body)
        let arm: CGFloat = count >= 8 ? 7 : (rugged ? 14 : 11)
        c.saveGState()
        if vintage {
            gradient(disk(0,0,radius-5),[white,metal,bevel],-radius,radius)
        }
        for _ in 0..<count {
            if vintage {
                fill(box(-9,-radius+10,18,13,6),ink)
                stroke(poly([-5,-radius+24,6,-radius+24]),white,3)
                c.rotate(by:.pi*2/CGFloat(count))
                continue
            }
            let rake: CGFloat = rugged ? 0 : (d.lights == 3 ? -13 : -4)
            let reach = radius-5
            fill(poly([-6,0,rake-arm,-reach,rake+arm,-reach,9,-9,6,0]),bevel,2)
            fill(poly([-6,-9,rake-arm,-reach,rake+arm*0.5,-reach,4,-10]),metal)
            stroke(poly([rake-arm+1,-reach,-5,-16]),white,2.6,0.77)
            c.rotate(by: .pi*2/CGFloat(count))
        }
        c.restoreGState()
        if vintage {
            let cap = disk(0,0,radius*0.48)
            gradient(cap,[white,0xd5e1e1,0x607686,0xd5dddb],-radius*0.4,radius*0.48)
            stroke(cap,ink,3)
            fill(disk(0,0,9),paint,3)
            return
        }
        let hub = radius*0.34
        fill(disk(0,0,hub),bevel,3)
        fill(disk(0,0,hub*0.51),metal,2)
        for _ in 0..<5 {
            fill(disk(0,hub*0.77,1.9),ink)
            c.rotate(by:.pi*0.4)
        }
    }

    private func lamps() {
        let b = belt
        let y = min(hood+27,sill-78)
        let pale = 0xfff7d2
        let width = max(51,min(105,d.frontAxle-r-13))
        switch d.lights {
        case 0:
            let x = min(43,width*0.60)
            fill(disk(x,y,26),0x7898ab,6)
            fill(disk(x-2,y-2,19),pale,3)
            fill(disk(x-7,y-8,9),white)
            stroke(poly([x-13,y+7,x+10,y+7]),0x95becd,4)
            fill(disk(x+36,y+4,9),0xffaa37,4)
        case 1:
            fill(box(9,y-22,width-5,40,9),0x7093a5,6)
            fill(box(14,y-17,width-15,23,5),pale)
            fill(box(width-14,y-18,16,31,4),0xf5a443,3)
            stroke(poly([20,y+9,width-23,y+9]),white,4)
        case 2:
            let end = width+12
            fill(poly([9,y-6,end,y-34,end-23,y+1,9,y+13,9,y-6]),0x638699,6)
            fill(poly([16,y-4,end-8,y-28,end-24,y-12,14,y+6]),pale)
            fill(disk(end-30,y-13,9),white,3)
            stroke(poly([end-18,y-13,end-8,y-25]),0xffb849,5)
        default:
            stroke(poly([9,y-6,width*0.55,y-19,width+8,y-26]),ink,22)
            stroke(poly([10,y-9,width*0.55,y-21,width+5,y-28]),0xc9fafb,8)
            stroke(poly([14,y+8,width*0.6,y-4]),white,5)
        }
        // Bumper insert, fog lamp, and the small reflected edge above the road.
        let reach = min(width-3,69)
        fill(poly([0,sill-72,reach-12,sill-67,reach,sill-33,0,sill-31]),ink,4)
        if rugged || d.lights == 0 {
            fill(disk(reach*0.50,sill-52,11),0x91a3a2,3)
            fill(disk(reach*0.50-1,sill-54,7),pale)
        } else {
            stroke(poly([13,sill-61,reach-17,sill-57]),0x9fb9ba,5)
            stroke(poly([12,sill-50,reach-14,sill-46]),0x536277,4)
        }
        stroke(poly([12,sill-34,reach-4,sill-29]),rugged ? 0x91a3a2 : bright,6)
        let rear = truck ? b+34 : b+7
        let red = 0xcd3829
        if [.van,.tall].contains(d.body) {
            let x = min(952,d.backlight-12)
            let lamp = poly([x-9,rear-72,x+18,rear-61,991,rear+42,912,rear+42,910,rear+5,x+4,rear,x-9,rear-72])
            gradient(lamp,[red,0xff633b,0xb7222a],rear-49,rear+37)
            stroke(lamp,ink,6)
            stroke(poly([x,rear-54,x+12,rear+12,924,rear+13]),0xffc37a,7)
            stroke(poly([936,rear+30,968,rear+30]),white,6)
        } else {
            let start = max(d.rearAxle+r+9,d.lights == 0 || truck ? 941 : 889)
            let lamp = box(start,rear,1000-start,39,10)
            gradient(lamp,[0xff7955,red,0x872334],rear,rear+39)
            stroke(lamp,ink,6)
            stroke(poly([start+10,rear+10,983,rear+10]),0xffbf84,6)
            stroke(poly([start+12,rear+27,min(start+36,982),rear+27]),white,5)
        }
        fill(poly([891,sill-29,1000,sill-65,993,sill-2,891,sill]),ink)
        fill(box(933,sill-52,44,11,5),0xf16a42,3)
        if !rugged { stroke(poly([920,sill-19,972,sill-31]),0x8d9fa7,6) }
    }

    private func roofTrim() {
        let x = d.roofStart, z = d.roofEnd, y = top
        if d.body == .touring && ![.camper,.outdoor,.workCargo,.mobileSales,.kitchenCar].contains(state) {
            let rail = poly([x+12,y+6,x+37,y-13,z-53,y-13,z-24,y+6])
            stroke(rail,ink,12)
            stroke(poly([x+32,y-11,z-60,y-11]),0xcad4cc,5)
            fill(box(x+42,y-10,13,15,3),ink)
            fill(box(z-79,y-10,13,15,3),ink)
        }
        if d.body == .tall && d.lights == 0 {
            let cap = CGMutablePath()
            cap.move(x-60,y+42)
            cap.curve(x-39,y+1,x-31,y,x,y)
            cap.curve(x+97,y-7,z-46,y-7,z,y)
            cap.curve(z+25,y+2,z+38,y+16,z+56,y+41)
            cap.line(z+34,y+41)
            cap.curve(z+21,y+22,z+11,y+19,z,y+18)
            cap.curve(z-70,y+12,x+76,y+11,x,y+18)
            cap.line(x-38,y+42)
            cap.closeSubpath()
            fill(cap,0xffe8ba,6)
            sweep(x-32,y+16,x+53,y-5,z,y+8,6,white)
        }
    }

    private func wear() {
        if state == .stock, finish.exterior < 85 {
            let dirt = min(1, CGFloat(85 - finish.exterior) / 27)
            fill(poly([0,sill-39,255,sill-62,330,sill-42,390,sill-46,505,sill-23,
                       670,sill-47,720,sill-75,955,sill-87,1000,sill,0,sill]),0x9b794c,0,dirt*0.68)
            for i in 0..<Int(dirt*90) {
                let x = CGFloat(300+(i*73)%385)
                let y = sill-14-CGFloat((i*17)%53)
                fill(disk(x,y,CGFloat(i%6)+2),i%2 == 0 ? 0x5c5143 : 0xe1bf8b,0,0.66)
            }
            if finish.exterior < 80 {
                for (x,y) in [(CGFloat(367),sill-83),(568,sill-60)] {
                    stroke(poly([x,y+5,x+48,y-4,x+85,y-5]),shadow,6)
                    stroke(poly([x+3,y+2,x+48,y-7,x+82,y-8]),0xe9debd,3)
                }
            }
        } else if [.serviced,.repaired,.refurbished].contains(state) {
            // A crisp reflected light band across freshly detailed paint.
            fill(poly([300,belt+7,437,belt+2,354,sill-33,281,sill-28]),white,0,0.2)
            fill(poly([458,belt+3,479,belt+2,393,sill-34,376,sill-34]),white,0,0.26)
            stroke(poly([287,sill-18,696,sill-24]),white,4,0.94)
            if state == .refurbished {
                if trim > 0 { stroke(poly([302,sill-45,695,sill-53]),0xffce71,8) }
                if trim == 2 { fill(box(365,belt+63,48,16,8),0xffce71,3) }
                stroke(poly([0,belt+48,998,belt+24]),ink,13)
                stroke(poly([0,belt+46,998,belt+22]),white,6)
            }
        }
    }

    private func livery() {
        let s = sill
        switch state {
        case .sportStreet, .sportDrift, .sportCircuit:
            let accent = state == .sportStreet ? white : 0xf8b834
            fill(poly([255,s-17,724,s-43,780,s+2,271,s+3]),ink)
            stroke(poly([251,s-16,744,s-34]),accent,8)
            if state == .sportDrift {
                for i in 0...trim+2 {
                    let x = CGFloat(302 + i*64)
                    fill(poly([x,s-21,x+33,s-23,x+191,belt+34,x+112,belt+69]),i%2 == 0 ? white : accent)
                }
            } else if state == .sportCircuit {
                fill(poly([0,belt+72,1000,belt+32,1000,s-51,0,s-24]),ink)
                fill(disk(448,belt+81,49),white,4)
                stroke(poly([431,belt+58,467,belt+58,444,belt+107]),ink,12)
            }
        case .welfareLiftSeat, .welfareWheelchair:
            let x: CGFloat = state == .welfareLiftSeat ? 403 : 603
            fill(box(0,s-64,999,39),0x287981)
            stroke(poly([0,s-70,997,s-70]),white,6)
            fill(disk(x,s-88,51),0x236795,5)
            if state == .welfareLiftSeat {
                stroke(poly([x-25,s-88,x+25,s-88]),white,15)
                stroke(poly([x,s-113,x,s-63]),white,15)
            } else {
                fill(disk(x-9,s-119,9),white)
                stroke(disk(x-13,s-75,19),white,6)
                stroke(poly([x-10,s-104,x-5,s-85,x+15,s-85,x+27,s-63]),white,8)
            }
        case .camper, .outdoor:
            fill(poly([282,s-16,365,s-58,401,s-47,465,s-104,512,s-54,579,s-80,735,s-12]),0x23454b)
            fill(poly([408,s-57,465,s-104,494,s-72,464,s-82,451,s-70,446,s-78]),white)
            fill(disk(544,s-91,15),0xffbb49)
        case .workCargo:
            for i in 0..<5 {
                let x = CGFloat(315+i*64)
                fill(poly([x,s-13,x+31,s-13,x+85,s-67,x+54,s-67]),0xf6b547)
            }
        default: break
        }
    }

    private func equipment() {
        let y = top
        let left = d.roofStart
        let right = d.roofEnd
        let center = (left+right)/2
        let lift = CGFloat(trim)*13
        if state == .serviced || state == .refurbished || state == .repaired {
            let x = d.roofStart + 40
            for (dx,dy,length) in [(CGFloat(0),CGFloat(8),CGFloat(27)),(35,30,12)] {
                let cx = x+dx, cy = y+dy, b = length*0.23
                fill(poly([cx,cy-length,cx+b,cy-b,cx+length,cy,cx+b,cy+b,cx,cy+length,cx-b,cy+b,cx-length,cy,cx-b,cy-b]),white)
            }
        }
        if [.van,.hatch,.touring].contains(d.body) {
            let z = d.roofEnd
            fill(poly([z-57,y+4,z+13,y+1,z+54,y+10,z+29,y+20,z,y+11]),shadow,4)
        }
        switch state {
        case .camper:
            let high = y-72-lift
            fill(poly([left-29,y+9,left+32,high,right-35,high,right+35,y+9,left-29,y+9]),0xefd8ad,7)
            fill(poly([left+32,high+5,right-39,high+5,right-26,high+18,left+21,high+18]),white)
            fill(poly([right-41,high+4,right+30,y+6,left+6,y+6,right-47,y-22]),0xc59265)
            fill(box(left+54,high+13,right-left-120,26,9),0x355164,4)
            for x in stride(from:left+105,to:right-89,by:100) {
                fill(poly([x,high+15,x+33,high+15,x+10,high+37,x-24,high+37]),0x95b9b9)
            }
            fill(box(left-29,y-8,right-left+64,20,9),white,5)
            if trim > 0 {
                for i in 0...4 { stroke(poly([935,y+47+CGFloat(i*35),973,y+47+CGFloat(i*35)]),ink,8) }
                for x: CGFloat in [935,973] { stroke(poly([x,y+20,x,y+218]),ink,8) }
            }
            if trim == 2 { fill(box(center-86,high-22,172,22,9),0x425b69,5) }
        case .workCargo, .outdoor:
            let span: CGFloat = state == .workCargo ? 535 : 316 + lift
            let x = min(905-span, max(135,center-span/2))
            let mounts = [max(left+24,x+22), min(right-44,x+span-40)]
            for mount in mounts { fill(box(mount,y-22,18,29),ink) }
            fill(box(x-9,y-25,span+18,17,6),0x394856,5)
            if state == .workCargo {
                for j in 0...trim {
                    let h = y-43-CGFloat(j)*17
                    fill(box(x-32,h,span+57,18,6),j%2 == 0 ? 0xf4af43 : 0x9caab3,4)
                }
                for t in [x+72,x+span-72] { stroke(poly([t,y-47-lift*1.4,t,y-19]),ink,10) }
            } else {
                fill(box(x+12,y-66-lift,span-24,41+lift,17),0xc89251,6)
                sweep(x+17,y-49-lift,x+28,y-67-lift,x+span-31,y-57-lift,6,0xffde91)
                stroke(poly([x+25,y-36,x+span-26,y-36]),0x85533c,10)
                for t in [x+74,x+span-74] { stroke(poly([t,y-65-lift,t,y-25]),ink,13) }
                if trim > 0 { fill(box(x-37,y-54,39,32,7),0xf5d98c,6) }
            }
        case .mobileSales, .kitchenCar:
            let kitchen = state == .kitchenCar
            let accent = kitchen ? 0xc6523d : 0x298276
            let x: CGFloat = truck ? d.backlight+9 : 525
            let h = y - (kitchen ? 62 : 23) - lift
            let w = 982-x
            fill(box(x,h,w,belt+65-h,14),0xf9e5bd,6)
            fill(box(x+25,h+70,w-50,belt-h-30,5),0x284251,7)
            let shelf = belt+26
            let panel = x+w-124
            fill(box(panel,h+84,87,shelf-h-99,6),0x3b5144,6)
            for i in 0..<4 {
                let line = h+104+CGFloat(i)*14
                if line < shelf-21 { stroke(poly([panel+13,line,panel+65,line]),0xe9d9b8,4) }
            }
            for i in 0..<3 {
                let bx = x+53+CGFloat(i)*33
                let sy = shelf - CGFloat(32+i%2*13)
                fill(box(bx+6,sy-12,12,18,3),white,3)
                fill(box(bx,sy,24,shelf-sy,6),i%2 == 0 ? accent : 0xe9b349,3)
                fill(box(bx+1,sy+11,22,9),white)
            }
            for i in 0..<3 {
                let px = x+70+CGFloat(i)*(w-156)/3
                stroke(poly([px,h+65,px,h+97]),ink,4)
                fill(disk(px,h+101,12),0xffdd85,3)
            }
            if kitchen {
                let cx = x+w/2
                fill(box(cx-49,shelf-16,98,18,8),0xe19032,4)
                fill(box(cx-52,shelf-29,104,15,6),0x6b422c,4)
                fill(box(cx-54,shelf-37,108,10,4),0x83a153,3)
                fill(box(cx-48,shelf-61,96,26,13),0xffbf5a,4)
            }
            fill(box(x+6,belt+27,w-12,18,6),0xca945f,5)
            for i in 0..<8 {
                fill(box(x-8+CGFloat(i)*(w+16)/8,h+18,(w+16)/8,56,9),i%2 == 0 ? accent : white,3)
            }
            stroke(poly([x+2,h+26,x+w,h+26]),white,7,0.60)
            stroke(poly([x+2,h+62,x+w,h+62]),ink,12,0.17)
            if kitchen {
                fill(box(x+w-107,h-45,62,44,6),0xaab4b2,6)
                for y in [h-34,h-23,h-12] { stroke(poly([x+w-97,y,x+w-58,y]),ink,4) }
            }
            if trim > 0 {
                fill(box(x+28,h-31,136,28,7),accent,4)
                for j in 0..<5 { fill(disk(x+48+CGFloat(j)*24,h-17,6),white) }
            }
        case .sportStreet, .sportDrift, .sportCircuit:
            let h = belt - (state == .sportStreet ? 32 : state == .sportDrift ? 73 : 109) - lift
            stroke(poly([914,belt+2,934,h]),ink,14)
            fill(poly([844,h+6,987,h-11,1003,h+7,862,h+18,844,h+6]),ink,5)
            stroke(poly([859,h+8,982,h-6]),0x6b8291,6)
            if state == .sportCircuit {
                fill(box(957,h-28,47,42,5),0xf0a232,5)
                stroke(poly([965,h-19,994,h-19]),0xffde92,5)
                fill(disk(990,h+2,4),ink)
            }
            stroke(poly([4,sill-3,88,sill]),ink,11)
            stroke(poly([d.frontAxle+r+4,sill,d.rearAxle-r-4,sill]),ink,12)
        case .welfareLiftSeat, .welfareWheelchair:
            let x: CGFloat = state == .welfareLiftSeat ? 335 : 490
            fill(box(x,sill-2,185+lift,21,4),0x809ba7,5)
            if trim > 0 { stroke(poly([x+8,sill+8,x+171,sill+8]),0xffb739,6) }
            if state == .welfareWheelchair { fill(box(977,belt+17,25,sill-belt-12,6),0x697d83,5) }
        default: break
        }
    }
}
