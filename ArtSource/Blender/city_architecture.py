"""Architectural profiles and miniature street furniture for the city library."""

import math

import build_used_car_dealers as dealer


class Architecture:
    def slab(self, name, x, y, z, w, d, h, r, material, *, layer="main", segments=4):
        """Extrude a rounded plan. z is the underside, r is independent of thickness."""
        r = min(r, min(w, d) * 0.499)
        outline = []
        for corner, (sx, sy) in enumerate(((1, 1), (-1, 1), (-1, -1), (1, -1))):
            for i in range(segments + 1):
                angle = math.pi / 2 * (corner + i / segments)
                outline.append((x + sx * (w / 2 - r) + r * math.cos(angle), y + sy * (d / 2 - r) + r * math.sin(angle)))
        n = len(outline)
        faces = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
        faces.extend((i, (i + 1) % n, (i + 1) % n + n, i + n) for i in range(n))
        return self.poly(name, [(u, v, t) for t in (z, z + h) for u, v in outline], faces, material, layer=layer)

    def lathe(self, name, x, y, z, profile, material, *, segments=16, layer="main"):
        """Turn a radius/height profile around Z, with closed ends."""
        verts = [
            (r * math.cos(i * math.tau / segments), r * math.sin(i * math.tau / segments), t)
            for r, t in profile
            for i in range(segments)
        ]
        n = len(verts)
        faces = [tuple(reversed(range(segments))), tuple(range(n - segments, n))]
        for j in range(0, n - segments, segments):
            for i in range(segments):
                a, b = j + i, j + (i + 1) % segments
                faces.append((a, b, b + segments, a + segments))
        obj = self.poly(name, verts, faces, material, layer=layer)
        obj.location = (x, y, z)
        return obj

    def hoop(self, name, x, y, z, radius, tube, material, *, start=0, arc=math.tau):
        # Vertical tubular loop. Explicit winding also covers its concave inner wall.
        vertices, faces = [], []
        steps, sides = 20, 8
        for i in range(steps + 1):
            a = start + arc * i / steps
            for j in range(sides):
                t = math.tau * j / sides
                r = radius + tube * math.cos(t)
                vertices.append((x + r * math.cos(a), y + tube * math.sin(t), z + r * math.sin(a)))
                if i < steps:
                    p, q = i * sides + j, i * sides + (j + 1) % sides
                    faces.append((p, q, q + sides, p + sides))
        if arc < math.tau:
            faces.extend([tuple(reversed(range(sides))), tuple(range(steps * sides, (steps + 1) * sides))])
        return self.mesh(name, vertices, faces, material)

    def border(self, x, y, w, d, *, tall=False):
        """A stone edged bed with staggered clumps, topiary and blossoms."""
        r = min(w, d) * 0.47
        self.slab("curb", x, y, 0.46, w, d, 0.76, r, "Stone_Trim", segments=3)
        self.slab("boxwood", x, y, 1.16, w - 0.6, d - 0.6, 1.45, r, "Hedge", segments=3)
        for i in range(3):
            offset = (i - 1) * (max(w, d) - 2 * r) * 0.44
            px, py = (x + offset, y) if w >= d else (x, y + offset)
            if tall and i == 2:
                self.cypress(px, py, r * 0.94)
            else:
                self.dome("foliage", px, py, 2.45, r * 0.86, "Leaf_Light", squash=0.68, layer="props")
                self.dome(
                    "blossom",
                    px,
                    py - r * 0.32,
                    2.52 + r * 0.5,
                    min(0.64, r * 0.38),
                    "Flower_Gold" if i == 1 else "Flower_Coral",
                    layer="props",
                )

    def cypress(self, x, y, radius):
        self.cylinder("stem", radius * 0.24, 3, (x, y, 2), "Wood", vertices=7)
        for i, mat in enumerate(("Hedge", "Leaf_Light")):
            r = radius * (1 - i * 0.22)
            self.lathe(
                "cypress",
                x,
                y,
                2.2 + i * radius * 1.38,
                [(r * 0.72, 0), (r, r * 0.6), (r * 0.75, r * 1.85), (r * 0.18, r * 3.5)],
                mat,
                segments=9,
            )

    def rotunda(self, x, y, radius, height, trim, *, z=0.5, floors=1, cap=True):
        """Projecting glazed bay with a masonry foot and a rolled cornice."""
        r = radius
        self.cylinder("bay-glass", r, height, (x, y, z + height / 2), "Glass_Cyan", vertices=24)
        self.cylinder("bay-skirt", r + 0.35, 1.4, (x, y, z + 0.7), "Stone_Trim", vertices=24)
        for i in range(12):
            a = math.tau * i / 12
            self.cylinder(
                "bay-post",
                min(0.5, r * 0.06),
                height,
                (x + r * math.cos(a), y + r * math.sin(a), z + height / 2),
                "Warm_White",
                vertices=6,
            )
        for i in range(1, floors):
            self.cylinder("bay-spandrel", r + 0.5, 1.45, (x, y, z + i * height / floors), trim, vertices=24)
        if cap:
            self.lathe(
                "bay-cornice",
                x,
                y,
                z + height - 0.5,
                [(r, 0), (r + 1, 0.45), (r + 1, 1.8), (r + 0.6, 2.15)],
                trim,
                segments=24,
            )
            self.cylinder("bay-lid", r - 0.2, 0.24, (x, y, z + height + 1.75), "Warm_White", vertices=24)

    def porte_cochere(self, x, y, width, height, accent):
        self.slab("entry-step", x, y - 1.7, 0.48, width + 1, 7, 0.48, 3, "Stone_Trim")
        self.slab("entry-glass", x, y, 0.8, width * 0.69, 3.6, height, 1.5, "Glass_Dark")
        for side in (-1, 1):
            self.cylinder(
                "entry-column", 0.58, height, (x + side * width * 0.4, y - 3.3, 0.8 + height / 2), accent, vertices=10
            )
            self.box(
                "entry-door",
                (width * 0.26, 0.3, height * 0.8),
                (x + side * width * 0.14, y - 1.89, 0.92 + height * 0.4),
                "Glass_Cyan",
            )
            self.box("entry-grip", (0.24, 0.24, 2.2), (x + side * 0.56, y - 2.08, 3.8), "Warm_White", layer="near")
        self.slab("entry-shade", x, y - 1.8, height + 0.6, width + 2, 8, 1.3, 3.8, accent)
        self.slab("entry-trim", x, y - 1.8, height + 1.9, width + 1.6, 7.6, 0.44, 3.6, "Warm_White")

    def parasol(self, x, y, z, radius, color):
        self.cylinder("pole", 0.23, 7, (x, y, z + 3.5), "Wood", vertices=8)
        for i in range(10):
            verts = [(x, y, z + 8.5)]
            for j in (i, i + 1):
                a = math.tau * j / 10
                verts.append((x + radius * math.cos(a), y + radius * math.sin(a), z + 6.6))
            verts += [(u, v, t - 0.46) for u, v, t in verts[:]]
            self.poly(
                "parasol",
                verts,
                [(0, 1, 2), (3, 4, 5), (0, 1, 4, 3), (1, 2, 5, 4), (2, 0, 3, 5)],
                color if i % 2 else "Warm_White",
            )
        self.dome("finial", x, y, z + 8.52, 0.48, color)

    def show_car(self, x, y, z, scale):
        """The dealership's three-dimensional rooftop mascot, visible at city zoom."""
        r = 3.42 * scale
        self.slab("marquee-base", x, y, z, 2 * r, 3.3 * scale, 1, scale, "Brand_Blue_Dark")
        self.slab("marquee-rim", x, y, z + 1, 2 * r, 3.3 * scale, 0.52, scale, "Brand_Orange")
        dealer.make_car(
            self.collection,
            self.root,
            "Coupe",
            (x, y, z + 1.52),
            dealer.MATERIALS["Brand_Orange"],
            rotation_z=0,
            scale=scale,
        )

    def tire_sign(self, x, y, z, r):
        self.hoop("tyre", x, y, z + r, r * 0.74, r * 0.27, "Tire")
        for radius, mat, depth in ((0.55, "Metal", 0.38), (0.43, "Glass_Dark", 0.42), (0.18, "Brand_Orange", 0.5)):
            self.cylinder("hub", r * radius, r * depth, (x, y, z + r), mat, rotation=(math.pi / 2, 0, 0))
        for i in range(3):
            self.box("spoke", (r * 0.94, r * 0.45, r * 0.085), (x, y, z + r), "Warm_White", rotation=(0, i * math.pi / 3, 0))

    def tote(self, x, y, z, scale, color):
        s = scale
        self.slab("bag", x, y, z, 12 * s, 6 * s, 11 * s, 1.4 * s, color)
        self.slab("lining", x, y, z + 11 * s, 10.5 * s, 4.6 * s, 0.16, 1.2 * s, "Glass_Dark")
        for side in (-1, 1):
            self.hoop("handle", x, y + side * 2 * s, z + 11 * s, 3.4 * s, 0.66 * s, "Warm_White", arc=math.pi)
        self.hoop("smile", x, y - 3 * s, z + 6 * s, 2.7 * s, 0.43 * s, "Warm_White", start=math.pi, arc=math.pi)

    def parcel(self, x, y, z, s):
        self.box("carton", (s, s * 0.82, s * 0.8), (x, y, z + s * 0.4), "Facade_Sand", bevel=s * 0.05)
        self.box("tape", (s * 0.19, s * 0.83, s * 0.81), (x, y, z + s * 0.4), "Brand_Orange")
        self.box("label", (s * 0.24, 0.18, s * 0.15), (x + s * 0.27, y - s * 0.41, z + s * 0.55), "Warm_White")

    def truck(self, x, y, color):
        """Cab-over delivery truck facing the road, centred on a loading bay."""
        self.box("van-box", (6.8, 9.8, 6.2), (x, y + 2, 5.3), "Warm_White", bevel=0.55)
        self.box("cargo-stripe", (6.98, 9.5, 1.6), (x, y + 2, 4.2), color)
        self.box("cab", (6.5, 4.6, 5.4), (x, y - 5, 4.1), color, bevel=0.75)
        self.slab("windscreen", x, y - 5.1, 3.8, 6.6, 4.68, 2.1, 0.9, "Glass_Dark")
        self.box("bumper", (6.6, 0.5, 0.7), (x, y - 7.28, 1.9), "Metal")
        for side in (-1, 1):
            self.box("headlight", (1, 0.3, 0.7), (x + side * 2.25, y - 7.3, 2.8), "Warm_White")
            for axle in (-4.9, 3.8):
                self.cylinder(
                    "wheel", 1.35, 1.1, (x + side * 2.93, y + axle, 1.86), "Tire", vertices=10, rotation=(0, math.pi / 2, 0)
                )
                self.cylinder(
                    "hub",
                    0.64,
                    1.2,
                    (x + side * 2.93, y + axle, 1.86),
                    "Metal",
                    vertices=8,
                    rotation=(0, math.pi / 2, 0),
                    layer="near",
                )
