"""Build the complete authored city-building library for UsedCarCity.

The library follows the runtime grid contract:

* 1 cell = 20 Blender/world units.
* Origins are at the footprint centre on the ground plane.
* The public/front edge is negative Y in Blender (positive Z in SceneKit).
* Every asset has an exact-size plinth.
* Detailed source geometry is merged by material and LOD layer before export.

Run with:
    blender --background --factory-startup --python build_city_asset_library.py
"""

from __future__ import annotations

from dataclasses import asdict, dataclass
import json
import math
from pathlib import Path
import sys
import zlib

import bpy
from mathutils import Vector


SCRIPT_DIR = Path(__file__).resolve().parent
PROJECT_DIR = SCRIPT_DIR.parent.parent
SOURCE_DIR = SCRIPT_DIR / "CityAssetLibrary"
PREVIEW_DIR = SOURCE_DIR / "previews"
RUNTIME_DIR = PROJECT_DIR / "UsedCarCity" / "Art.scnassets" / "CityBuildings"
BLEND_PATH = SOURCE_DIR / "used_car_city_asset_library.blend"
MANIFEST_PATH = SOURCE_DIR / "city_asset_manifest.json"

if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))
import build_used_car_dealers as dealer  # noqa: E402
from city_architecture import Architecture  # noqa: E402


@dataclass(frozen=True)
class AssetSpec:
    asset_id: str
    category: str
    cells_w: int
    cells_d: int
    nominal_height: float
    variant: int = 0

    @property
    def width(self) -> float:
        return self.cells_w * 20.0

    @property
    def depth(self) -> float:
        return self.cells_d * 20.0


ASSETS = [
    AssetSpec("residentialCottage", "generalResidential", 4, 4, 7, 0),
    AssetSpec("residentialGable", "generalResidential", 4, 4, 8, 1),
    AssetSpec("residentialFlat", "generalResidential", 4, 4, 7, 2),
    AssetSpec("residentialTwin", "generalResidential", 4, 4, 8, 3),
    AssetSpec("residentialApartment", "generalResidential", 4, 4, 13, 4),
    AssetSpec("luxuryCourtyard", "luxuryResidential", 4, 4, 8, 0),
    AssetSpec("luxuryGarage", "luxuryResidential", 4, 4, 9, 1),
    AssetSpec("luxuryPool", "luxuryResidential", 4, 4, 8, 2),
    AssetSpec("luxuryTerrace", "luxuryResidential", 4, 4, 10, 3),
    AssetSpec("commercialAutoDealer", "commercial", 4, 4, 10, 0),
    AssetSpec("commercialGasStation", "commercial", 4, 4, 7, 1),
    AssetSpec("commercialConvenience", "commercial", 4, 4, 7, 2),
    AssetSpec("commercialRestaurant", "commercial", 4, 4, 8, 3),
    AssetSpec("commercialShopping", "commercial", 4, 4, 12, 4),
    AssetSpec("commercialRoadside", "commercial", 4, 4, 9, 5),
    AssetSpec("commercialRegionalMall", "commercial", 9, 9, 17, 6),
    AssetSpec("industrialFactory", "industrial", 9, 9, 13, 0),
    AssetSpec("industrialWarehouse", "industrial", 9, 4, 12, 1),
    AssetSpec("industrialLoadingWarehouse", "industrial", 9, 4, 11, 2),
    AssetSpec("industrialTankWorks", "industrial", 9, 9, 12, 3),
    AssetSpec("industrialSmokestack", "industrial", 9, 9, 18, 4),
    AssetSpec("downtownMixedUse", "downtown", 4, 4, 28, 0),
    AssetSpec("downtownOffice", "downtown", 4, 4, 34, 1),
    AssetSpec("downtownApartment", "downtown", 4, 4, 30, 2),
    AssetSpec("downtownParkingStructure", "downtown", 4, 4, 18, 3),
    AssetSpec("downtownCornerBlock", "downtown", 4, 4, 36, 4),
    AssetSpec("downtownOfficePlaza", "downtown", 9, 4, 44, 5),
    AssetSpec("downtownTwinTower", "downtown", 9, 4, 50, 6),
    AssetSpec("downtownResidentialTower", "downtown", 9, 4, 40, 7),
    AssetSpec("highwayLogistics", "highway", 4, 4, 12, 0),
    AssetSpec("highwayBigBox", "highway", 4, 4, 11, 1),
    AssetSpec("highwayMotorHotel", "highway", 4, 4, 15, 2),
    AssetSpec("surfaceParking", "parking", 4, 4, 1, 0),
    AssetSpec("playerSmallDealer", "playerFacility", 2, 2, 10, 0),
    AssetSpec("playerMediumDealer", "playerFacility", 3, 3, 13, 1),
    AssetSpec("playerLargeDealer", "playerFacility", 4, 4, 14, 2),
    AssetSpec("playerDisplayParking", "playerFacility", 2, 2, 1, 3),
    AssetSpec("playerServiceWorkshop", "playerFacility", 2, 3, 11, 4),
    AssetSpec("playerBodyShop", "playerFacility", 2, 3, 12, 5),
    AssetSpec("playerCarWash", "playerFacility", 1, 2, 7, 6),
    AssetSpec("playerVehicleYard", "playerFacility", 3, 3, 2, 7),
    AssetSpec("playerOffice", "playerFacility", 1, 1, 12, 8),
    AssetSpec("playerPartsWarehouse", "playerFacility", 2, 2, 10, 9),
    AssetSpec("playerAuctionHouse", "playerFacility", 4, 4, 14, 10),
    AssetSpec("playerLogisticsCenter", "playerFacility", 4, 4, 13, 11),
    AssetSpec("playerHeadquarters", "playerFacility", 3, 3, 34, 12),
]


def add_library_materials() -> None:
    dealer.material("Facade_White", (0.93, 0.92, 0.87, 1), roughness=0.56)
    dealer.material("Facade_Sand", (0.76, 0.63, 0.46, 1), roughness=0.70)
    dealer.material("Facade_Brick", (0.48, 0.13, 0.075, 1), roughness=0.76)
    dealer.material("Facade_Sage", (0.39, 0.51, 0.31, 1), roughness=0.70)
    dealer.material("Facade_Teal", (0.025, 0.36, 0.42, 1), roughness=0.42)
    dealer.material("Glass_Dark", (0.018, 0.075, 0.115, 1), roughness=0.12, metallic=0.28)
    dealer.material("Glass_Cyan", (0.055, 0.38, 0.50, 1), roughness=0.13, metallic=0.22)
    dealer.material("Glass_Gold", (0.38, 0.25, 0.10, 1), roughness=0.18, metallic=0.20)
    dealer.material("Roof_Copper", (0.08, 0.36, 0.33, 1), roughness=0.42, metallic=0.35)
    dealer.material("Roof_Orange", (0.79, 0.22, 0.035, 1), roughness=0.56)
    dealer.material("Roof_Charcoal", (0.055, 0.065, 0.075, 1), roughness=0.48, metallic=0.10)
    dealer.material("Industrial_Blue", (0.16, 0.34, 0.46, 1), roughness=0.48, metallic=0.20)
    dealer.material("Industrial_Green", (0.21, 0.34, 0.25, 1), roughness=0.56, metallic=0.14)
    dealer.material("Concrete_Dark", (0.25, 0.27, 0.27, 1), roughness=0.82)
    dealer.material("Concrete_Mid", (0.54, 0.55, 0.52, 1), roughness=0.80)
    dealer.material("Pool_Tile", (0.015, 0.43, 0.61, 1), roughness=0.18, metallic=0.08)
    dealer.material("Wood", (0.35, 0.15, 0.055, 1), roughness=0.68)
    dealer.material("Awning_Red", (0.72, 0.035, 0.025, 1), roughness=0.48)
    dealer.material("Purple", (0.31, 0.10, 0.46, 1), roughness=0.44)
    # Hand-painted, sunlit toy-town colours (linear Blender colour space).
    palette = {
        "Brand_Blue": (0.026, 0.19, 0.57, 1),
        "Brand_Orange": (1.0, 0.265, 0.032, 1),
        "Asphalt": (0.125, 0.157, 0.19, 1),
        "Asphalt_Light": (0.19, 0.23, 0.265, 1),
        "Industrial_Blue": (0.11, 0.27, 0.39, 1),
        "Glass_Blue": (0.025, 0.10, 0.17, 1),
        "Facade_White": (0.93, 0.85, 0.65, 1),
        "Facade_Sand": (0.83, 0.61, 0.36, 1),
        "Facade_Brick": (0.64, 0.24, 0.13, 1),
        "Facade_Sage": (0.43, 0.64, 0.40, 1),
        "Facade_Teal": (0.10, 0.43, 0.44, 1),
        "Glass_Cyan": (0.055, 0.31, 0.45, 1),
        "Glass_Dark": (0.035, 0.12, 0.19, 1),
        "Glass_Gold": (0.18, 0.30, 0.34, 1),
        "Roof_Orange": (0.83, 0.22, 0.07, 1),
        "Roof_Red": (0.60, 0.12, 0.09, 1),
        "Roof_Blue": (0.045, 0.23, 0.49, 1),
        "Roof_Copper": (0.055, 0.34, 0.31, 1),
        "Lawn": (0.33, 0.55, 0.14, 1),
        "Hedge": (0.10, 0.32, 0.085, 1),
        "Leaf_Light": (0.34, 0.59, 0.12, 1),
        "Metal": (0.37, 0.45, 0.48, 1),
    }
    for name, color in palette.items():
        mat = dealer.MATERIALS[name]
        mat.diffuse_color = color
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Metallic"].default_value = 0.0
        bsdf.inputs["Roughness"].default_value = 0.68
    dealer.material("Glass_Glint", (0.40, 0.70, 0.78, 1), roughness=0.42)
    dealer.material("Stone_Trim", (0.89, 0.78, 0.55, 1), roughness=0.78)
    dealer.material("Flower_Coral", (0.95, 0.23, 0.16, 1), roughness=0.8)
    dealer.material("Flower_Gold", (1.0, 0.66, 0.075, 1), roughness=0.8)
    # Light roof membranes keep roof equipment legible.
    dealer.material("Roof_Deck", (0.42, 0.45, 0.47, 1), roughness=0.85)
    dealer.material("Roof_Deck_Warm", (0.60, 0.50, 0.40, 1), roughness=0.85)
    dealer.material("Roof_Deck_Green", (0.36, 0.52, 0.42, 1), roughness=0.85)
    dealer.material("Solar_Panel", (0.03, 0.09, 0.26, 1), roughness=0.25)
    dealer.material("Beacon_Red", (0.95, 0.10, 0.08, 1), roughness=0.5)


def stable_hash(text: str) -> int:
    """Deterministic per-name variety; Python's hash() changes every run."""
    return zlib.crc32(text.encode("utf-8"))


# Masses that receive a pitched roof, parked cars or a tower shaft on top and
# therefore must not get the automatic flat-roof kit.
NO_ROOF_KIT = {
    "showroom", "cafe", "mall-atrium", "retail-hall", "factory-main",
    "warehouse-hall", "parking-core", "logistics-hall", "bigbox",
    "service-hall", "auction-hall", "player-logistics", "hq-podium",
    "courtyard-west", "courtyard-east",
}


def mark_new(collection: bpy.types.Collection, existing: set[str], layer: str) -> None:
    for obj in collection.all_objects:
        if obj.name not in existing:
            obj["lod_layer"] = layer


class Builder(Architecture):
    def __init__(self, spec: AssetSpec):
        self.spec = spec
        self.collection = bpy.data.collections.new(f"Asset_{spec.asset_id}")
        self.root = dealer.empty(f"ROOT_{spec.asset_id}", self.collection)
        self.root["city_asset_id"] = spec.asset_id
        self.root["footprint_cells"] = f"{spec.cells_w}x{spec.cells_d}"
        self.root["front_edge"] = "negative_y"

    @property
    def width(self) -> float:
        return self.spec.width

    @property
    def depth(self) -> float:
        return self.spec.depth

    def box(
        self,
        name: str,
        dimensions: tuple[float, float, float],
        location: tuple[float, float, float],
        material: str,
        *,
        bevel: float = 0.0,
        rotation: tuple[float, float, float] = (0, 0, 0),
        layer: str = "main",
        parent: bpy.types.Object | None = None,
    ) -> bpy.types.Object:
        obj = dealer.box(
            name,
            self.collection,
            dimensions,
            location,
            dealer.MATERIALS[material],
            bevel=bevel,
            rotation=rotation,
            parent=parent or self.root,
        )
        obj["lod_layer"] = layer
        return obj

    def cylinder(
        self,
        name: str,
        radius: float,
        depth: float,
        location: tuple[float, float, float],
        material: str,
        *,
        vertices: int = 16,
        rotation: tuple[float, float, float] = (0, 0, 0),
        layer: str = "main",
    ) -> bpy.types.Object:
        obj = dealer.cylinder(
            name,
            self.collection,
            radius,
            depth,
            location,
            dealer.MATERIALS[material],
            vertices=vertices,
            rotation=rotation,
            parent=self.root,
        )
        obj["lod_layer"] = layer
        return obj

    def poly(self, name, vertices, faces, material, *, layer="main"):
        """Custom convex mesh. Faces are re-wound outward so single-sided
        runtime materials never cull a slope."""
        centre = Vector((0, 0, 0))
        for vertex in vertices:
            centre += Vector(vertex)
        centre /= len(vertices)
        fixed = []
        for face in faces:
            points = [Vector(vertices[i]) for i in face]
            normal = (points[1] - points[0]).cross(points[2] - points[0])
            middle = sum(points, Vector((0, 0, 0))) / len(points)
            fixed.append(tuple(reversed(face)) if normal.dot(middle - centre) < 0 else tuple(face))
        return self.mesh(name, vertices, fixed, material, layer=layer)

    def mesh(self, name, vertices, faces, material, *, layer="main"):
        mesh = bpy.data.meshes.new(name + "_Mesh")
        mesh.from_pydata([tuple(v) for v in vertices], [], faces)
        mesh.materials.append(dealer.MATERIALS[material])
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        obj.parent = self.root
        obj["lod_layer"] = layer
        self.collection.objects.link(obj)
        return obj

    def wedge(self, name, x, y, width, depth, base_z, rise, material, *, high=1, axis="y", layer="main"):
        """Mono-pitch prism rising toward +axis (high=1) or -axis (high=-1)."""
        hw, hd = width / 2, depth / 2
        if axis == "y":
            pts = [(-hw, -hd, 0), (hw, -hd, 0), (hw, hd, 0), (-hw, hd, 0),
                   (-hw, high * hd, rise), (hw, high * hd, rise)]
        else:
            pts = [(-hw, -hd, 0), (-hw, hd, 0), (hw, hd, 0), (hw, -hd, 0),
                   (high * hw, -hd, rise), (high * hw, hd, rise)]
        vertices = [(x + px, y + py, base_z + pz) for px, py, pz in pts]
        if high == 1:
            faces = [(0, 1, 2, 3), (0, 1, 5, 4), (3, 2, 5, 4), (0, 3, 4), (1, 2, 5)]
        else:
            faces = [(0, 1, 2, 3), (3, 2, 5, 4), (0, 1, 5, 4), (0, 3, 4), (1, 2, 5)]
        return self.poly(name, vertices, faces, material, layer=layer)

    def barrel(self, name, x, y, width, depth, base_z, rise, material, *, along="x", segments=10):
        """Barrel-vault roof whose ridge runs along the given axis."""
        vertices = []
        for i in range(segments + 1):
            angle = math.pi * i / segments
            if along == "x":
                py, pz = -depth / 2 * math.cos(angle), rise * math.sin(angle)
                vertices += [(x - width / 2, y + py, base_z + pz), (x + width / 2, y + py, base_z + pz)]
            else:
                px, pz = -width / 2 * math.cos(angle), rise * math.sin(angle)
                vertices += [(x + px, y - depth / 2, base_z + pz), (x + px, y + depth / 2, base_z + pz)]
        faces = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(segments)]
        faces.append(tuple(2 * i for i in range(segments + 1)))
        faces.append(tuple(2 * i + 1 for i in range(segments + 1)))
        faces.append((0, 1, 2 * segments + 1, 2 * segments))
        obj = self.poly(name, vertices, faces, material)
        # Ribs give the vault a standing-seam rhythm.
        ribs = max(3, round((width if along == "x" else depth) / 9))
        for r in range(ribs + 1):
            t = r / ribs - 0.5
            rib = []
            for i in range(segments + 1):
                angle = math.pi * i / segments
                pz = (rise + 0.35) * math.sin(angle)
                if along == "x":
                    py = -(depth / 2 + 0.2) * math.cos(angle)
                    px = x + t * (width - 1.6)
                    rib += [(px - 0.4, y + py, base_z + pz), (px + 0.4, y + py, base_z + pz)]
                else:
                    px = -(width / 2 + 0.2) * math.cos(angle)
                    py = y + t * (depth - 1.6)
                    rib += [(x + px, py - 0.4, base_z + pz), (x + px, py + 0.4, base_z + pz)]
            rib_faces = [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(segments)]
            rib_faces.append(tuple(2 * i for i in range(segments + 1)))
            rib_faces.append(tuple(2 * i + 1 for i in range(segments + 1)))
            rib_faces.append((0, 1, 2 * segments + 1, 2 * segments))
            self.poly(name + f"-rib-{r}", rib, rib_faces, "Stone_Trim", layer="near")
        return obj

    def dome(self, name, x, y, z, radius, material, *, squash=0.6, layer="main"):
        obj = dealer.ico_sphere(name, self.collection, radius, (x, y, z),
                                dealer.MATERIALS[material], subdivisions=2, parent=self.root)
        obj.scale = (1, 1, squash)
        obj["lod_layer"] = layer
        return obj

    def roof_tree(self, name, x, y, z, scale=1.0):
        self.cylinder(name + "-trunk", 0.4 * scale, 3.0 * scale, (x, y, z + 1.5 * scale), "Trunk", vertices=8, layer="near")
        self.dome(name + "-canopy", x, y, z + 4.3 * scale, 2.4 * scale, "Hedge", squash=0.9, layer="near")
        self.dome(name + "-canopy-top", x + 0.5 * scale, y - 0.2 * scale, z + 5.8 * scale, 1.8 * scale, "Leaf_Light", squash=0.9, layer="near")

    def water_tank(self, name, x, y, z, scale=1.0):
        for dx in (-1, 1):
            for dy in (-1, 1):
                self.box(name + "-leg", (0.35 * scale, 0.35 * scale, 2.2 * scale),
                         (x + dx * 1.3 * scale, y + dy * 1.3 * scale, z + 1.1 * scale), "Metal", layer="near")
        self.cylinder(name + "-drum", 2.2 * scale, 3.4 * scale, (x, y, z + 3.9 * scale), "Warm_White", vertices=14)
        self.dome(name + "-lid", x, y, z + 5.6 * scale, 2.25 * scale, "Roof_Blue", squash=0.35)
        self.cylinder(name + "-band", 2.28 * scale, 0.4 * scale, (x, y, z + 3.4 * scale), "Brand_Blue", vertices=14, layer="near")

    def antenna(self, name, x, y, z, height):
        self.cylinder(name + "-mast", 0.34, height, (x, y, z + height / 2), "Metal", vertices=8)
        self.cylinder(name + "-base", 1.1, 1.6, (x, y, z + 0.8), "Concrete_Mid", vertices=10)
        for i, t in enumerate((0.45, 0.65, 0.82)):
            span = 4.2 - i * 1.1
            self.box(name + f"-yard-{i}", (span, 0.26, 0.26), (x, y, z + height * t), "Metal", layer="near")
            self.box(name + f"-yard-b-{i}", (0.26, span, 0.26), (x, y, z + height * t), "Metal", layer="near")
        self.box(name + "-beacon", (0.9, 0.9, 0.9), (x, y, z + height + 0.3), "Beacon_Red", bevel=0.25)

    def helipad(self, name, x, y, z, radius):
        self.cylinder(name + "-ring", radius + 0.7, 0.5, (x, y, z + 0.25), "Safety_Yellow", vertices=24)
        self.cylinder(name + "-pad", radius, 0.62, (x, y, z + 0.31), "Concrete_Dark", vertices=24)
        bar = radius * 0.9
        self.box(name + "-h-left", (radius * 0.18, bar, 0.08), (x - radius * 0.3, y, z + 0.66), "Warm_White", layer="near")
        self.box(name + "-h-right", (radius * 0.18, bar, 0.08), (x + radius * 0.3, y, z + 0.66), "Warm_White", layer="near")
        self.box(name + "-h-bar", (radius * 0.6, radius * 0.18, 0.08), (x, y, z + 0.66), "Warm_White", layer="near")

    def billboard(self, name, text, x, y, z, width, height, accent="Brand_Blue"):
        """Free-standing rooftop sign facing the street."""
        for dx in (-1, 1):
            self.box(name + "-post", (0.6, 0.6, height * 0.5 + 1.2),
                     (x + dx * width * 0.36, y + 0.6, z + height * 0.25 + 0.6), "Metal")
            self.box(name + "-brace", (0.4, 3.2, 0.4), (x + dx * width * 0.36, y + 2.0, z + 1.4),
                     "Metal", rotation=(0.5, 0, 0), layer="near")
        self.sign(name, text, x, y, z + height * 0.5 + 1.2, width, height, accent)

    def solar_array(self, name, x, y, z, columns=3, scale=1.0):
        for i in range(columns):
            px = x + (i - (columns - 1) / 2) * 3.5 * scale
            self.box(name + "-frame", (3.1 * scale, 4.6 * scale, 0.24), (px, y, z + 1.0 * scale),
                     "Metal", rotation=(-0.32, 0, 0), layer="near")
            self.box(name + "-cell", (2.8 * scale, 4.3 * scale, 0.12), (px, y, z + 1.14 * scale),
                     "Solar_Panel", rotation=(-0.32, 0, 0), layer="near")

    def parapet(self, name, x, y, width, depth, z, trim, *, deck="Roof_Deck", height=1.5, radius=None):
        r = radius or min(width, depth) * 0.12
        self.slab(name + "-rim", x, y, z - 0.08, width + 0.4, depth + 0.4, height * 0.62, r, trim)
        self.slab(name + "-coping", x, y, z + height * 0.62 - 0.08, width + 0.55, depth + 0.55, 0.32, r, "Warm_White")
        self.slab(name + "-deck", x, y, z + height * 0.62 + 0.24, width - 1.6, depth - 1.6, 0.12, r - 0.8, deck)

    def roof_kit(self, name, x, y, width, depth, z, trim):
        """Parapet, coloured deck and service clutter for any flat roof."""
        seed = stable_hash(self.spec.asset_id + name)
        deck = ("Roof_Deck", "Roof_Deck_Warm", "Roof_Deck_Green")[seed % 3]
        self.parapet(name + "-roof", x, y, width, depth, z, trim, deck=deck)
        small = min(width, depth)
        if small < 11:
            return
        top = z + 1.29
        flip = 1 if seed % 2 else -1
        # Stair bulkhead with a door: the roof is a place people can reach.
        bw, bd = min(6.5, width * 0.24), min(5.5, depth * 0.24)
        bx, by = x + flip * width * 0.27, y + depth * 0.24
        self.box(name + "-bulkhead", (bw, bd, 4.4), (bx, by, top + 2.2), "Concrete_Light", bevel=0.2)
        self.box(name + "-bulkhead-cap", (bw + 0.7, bd + 0.7, 0.5), (bx, by, top + 4.6), trim, bevel=0.12)
        self.box(name + "-bulkhead-door", (bw * 0.36, 0.16, 3.0), (bx, by - bd / 2 - 0.06, top + 1.5), "Roof_Blue", layer="near")
        unit = max(0.75, min(1.5, small / 26))
        self.rooftop(name + "-ac", x - flip * width * 0.24, y + depth * 0.20, top + 0.85 * unit, scale=unit)
        for i in range(2):
            self.cylinder(name + f"-vent-{i}", 0.5 * unit, 1.6 * unit,
                          (x - flip * width * 0.08 + i * 1.8 * unit, y - depth * 0.30, top + 0.8 * unit),
                          "Metal", vertices=8, layer="near")
        if small >= 22:
            if seed % 4 < 2:
                self.water_tank(name + "-tank", x - flip * width * 0.27, y - depth * 0.20, top, scale=min(1.4, small / 30))
            else:
                self.solar_array(name + "-solar", x - flip * width * 0.20, y - depth * 0.18, top,
                                 columns=3 if width < 44 else 5, scale=min(1.3, small / 30))
        if width >= 44 and depth >= 30:
            self.rooftop(name + "-ac-b", x + flip * width * 0.05, y - depth * 0.05, top + 0.85 * unit, scale=unit)

    def nobori(self, name, x, y, color, height=11.0):
        """Roadside sales banner on a pole: the signature of a used-car lot."""
        self.box(name + "-pole", (0.32, 0.32, height), (x, y, 0.6 + height / 2), "Warm_White")
        self.box(name + "-arm", (2.5, 0.22, 0.22), (x + 1.2, y, 0.5 + height), "Warm_White", layer="near")
        self.box(name + "-flag", (2.2, 0.14, height * 0.62), (x + 1.3, y, 0.5 + height * 0.67), color)
        self.box(name + "-flag-band", (2.24, 0.18, height * 0.10), (x + 1.3, y, 0.5 + height * 0.80), "Warm_White", layer="near")

    def nobori_row(self, name, y, x_from, x_to, count):
        colors = ("Brand_Orange", "Brand_Blue", "Brand_Orange", "Brand_Blue")
        for i in range(count):
            x = x_from + (x_to - x_from) * i / max(1, count - 1)
            self.nobori(f"{name}-{i}", x, y, colors[i % len(colors)])

    def lamp_post(self, name, x, y, height=15.0, arm=1):
        self.box(name + "-pole", (0.42, 0.42, height), (x, y, 0.6 + height / 2), "Charcoal")
        self.box(name + "-foot", (1.1, 1.1, 1.0), (x, y, 1.1), "Concrete_Mid", bevel=0.15)
        self.box(name + "-arm", (3.0, 0.36, 0.36), (x + arm * 1.3, y, 0.5 + height), "Charcoal", layer="near")
        self.box(name + "-head", (1.7, 1.0, 0.45), (x + arm * 2.5, y, 0.4 + height), "Charcoal", bevel=0.1)
        self.box(name + "-light", (1.4, 0.8, 0.14), (x + arm * 2.5, y, 0.12 + height), "Light_Emissive", layer="near")

    def vending(self, name, x, y, color="Beacon_Red"):
        self.box(name, (2.2, 1.6, 4.4), (x, y, 2.8), color, bevel=0.12)
        self.box(name + "-window", (1.7, 0.12, 2.0), (x, y - 0.84, 3.6), "Glass_Glint", layer="near")
        self.box(name + "-slot", (1.5, 0.12, 0.6), (x, y - 0.84, 1.5), "Charcoal", layer="near")

    def bollards(self, name, y, x_from, x_to, count, color="Safety_Yellow"):
        for i in range(count):
            x = x_from + (x_to - x_from) * i / max(1, count - 1)
            self.cylinder(f"{name}-{i}", 0.45, 2.4, (x, y, 1.8), color, vertices=8, layer="props")

    def picket_fence(self, name, y, x_from, x_to, gap=None):
        """Low white fence along the front edge, with an optional gate gap."""
        segments = [(x_from, x_to)] if gap is None else [(x_from, gap[0]), (gap[1], x_to)]
        for index, (a, b) in enumerate(segments):
            if b - a < 2:
                continue
            self.box(f"{name}-rail-{index}", (b - a, 0.3, 0.4), ((a + b) / 2, y, 2.4), "Warm_White", layer="near")
            self.box(f"{name}-rail-low-{index}", (b - a, 0.3, 0.4), ((a + b) / 2, y, 1.4), "Warm_White", layer="near")
            posts = max(2, round((b - a) / 3.2))
            for i in range(posts + 1):
                self.box(f"{name}-post-{index}", (0.5, 0.5, 2.8), (a + (b - a) * i / posts, y, 1.9), "Warm_White", layer="near")

    def tyre_stack(self, name, x, y, count=4):
        for i in range(count):
            self.cylinder(f"{name}-{i}", 1.5, 0.8, (x, y, 1.0 + i * 0.82), "Tire", vertices=12, layer="props")

    def drum(self, name, x, y, color):
        self.cylinder(name, 1.1, 3.0, (x, y, 2.1), color, vertices=12, layer="props")
        self.cylinder(name + "-rim", 1.16, 0.3, (x, y, 3.0), "Metal", vertices=12, layer="props")

    def turntable(self, name, x, y, index, radius=6.5):
        """Raised display stage with a hero car and corner spotlights."""
        self.cylinder(name + "-base", radius, 1.0, (x, y, 1.1), "Warm_White", vertices=24)
        self.cylinder(name + "-rim", radius + 0.3, 0.5, (x, y, 0.85), "Brand_Orange", vertices=24)
        existing = {obj.name for obj in self.collection.all_objects}
        dealer.make_car(self.collection, self.root, name + "-car", (x, y, 1.75),
                        dealer.CAR_COLORS[index % len(dealer.CAR_COLORS)],
                        rotation_z=math.radians(60), scale=1.55, suv=False)
        mark_new(self.collection, existing, "props")

    def lot(self, surface: str, *, accent: str | None = None) -> None:
        w, d = self.width, self.depth
        r = min(w, d) * 0.086
        self.slab("paving", 0, 0, 0, w, d, 0.34, r, "Concrete_Warm")
        self.slab("surface", 0, 0, 0.34, w - 1.45, d - 1.45, 0.16, r - 0.7, surface)
        # Break up the perimeter at the driveway. Keep the pavement flush there.
        if w >= 40:
            for side in (-1, 1):
                self.slab(
                    "side-kerb", side * (w / 2 - 0.85), 0, 0.3, 1.15, d - 2 * r, 0.76, 0.5, "Concrete_Light", segments=2
                )
                if side == -1 and self.spec.asset_id in {
                    "playerSmallDealer",
                    "playerMediumDealer",
                    "playerLargeDealer",
                    "playerServiceWorkshop",
                }:
                    continue
                self.slab(
                    "gate-curb", side * w * 0.335, -d / 2 + 1, 0.31, w * 0.19, 1.18, 0.6, 0.5, "Concrete_Light", segments=2
                )
                if accent:
                    self.slab(
                        "gate-inlay",
                        side * w * 0.335,
                        -d / 2 + 1,
                        0.91,
                        w * 0.15,
                        0.65,
                        0.08,
                        0.3,
                        accent,
                        layer="near",
                        segments=2,
                    )
        if w >= 80 and surface != "Lawn":
            for side in (-1, 1):
                self.border(side * (w / 2 - 3.75), -d * 0.06, 3.6, d * 0.32, tall=True)

    def car(
        self,
        name: str,
        x: float,
        y: float,
        index: int,
        *,
        rotation: float = math.radians(90),
        scale: float = 1.58,
        suv: bool = False,
    ) -> None:
        existing = {obj.name for obj in self.collection.all_objects}
        dealer.make_car(
            self.collection,
            self.root,
            name,
            (x, y, 0.68),
            dealer.CAR_COLORS[index % len(dealer.CAR_COLORS)],
            rotation_z=rotation,
            scale=scale,
            suv=suv,
        )
        mark_new(self.collection, existing, "props")

    def tree(self, name: str, x: float, y: float, scale: float = 1.0) -> None:
        existing = {obj.name for obj in self.collection.all_objects}
        dealer.make_tree(self.collection, self.root, name, x, y, scale=scale)
        mark_new(self.collection, existing, "main")

    def rooftop(self, name: str, x: float, y: float, z: float, scale: float = 1.0) -> None:
        existing = {obj.name for obj in self.collection.all_objects}
        dealer.make_rooftop_hvac(self.collection, self.root, name, (x, y, z), scale=scale)
        mark_new(self.collection, existing, "near")

    def gable(
        self,
        name: str,
        x: float,
        y: float,
        width: float,
        depth: float,
        base_z: float,
        rise: float,
        material: str,
    ) -> None:
        obj = dealer.gable_roof(
            name,
            self.collection,
            width,
            depth,
            rise,
            (x, y, base_z),
            dealer.MATERIALS[material],
            parent=self.root,
        )
        obj["lod_layer"] = "main"
        self.box(name + "-fascia", (width, depth, 0.8), (x, y, base_z), "Stone_Trim", bevel=0.18)
        angle = math.atan2(rise, depth / 2)
        length = math.hypot(rise, depth / 2)
        for i in range(max(3, round(width / 7))):
            px = x + (i + 0.5) * width / max(3, round(width / 7)) - width / 2
            for side in (-1, 1):
                self.box(name + "-standing-seam", (0.32, length * 0.97, 0.27),
                         (px, y + side * depth / 4, base_z + rise / 2 + 0.20), material,
                         rotation=(-side * angle, 0, 0), layer="near")
        self.box(name + "-ridge-cap", (width * 0.98, 1.2, 0.75),
                 (x, y, base_z + rise + 0.25), material, bevel=0.25)

    def hip(
        self,
        name: str,
        x: float,
        y: float,
        width: float,
        depth: float,
        base_z: float,
        rise: float,
        material: str,
    ) -> None:
        half_w = width / 2
        half_d = depth / 2
        ridge = min(width * 0.24, max(0.1, half_w - depth * 0.32))
        vertices = [
            (-half_w, -half_d, 0),
            (half_w, -half_d, 0),
            (half_w, half_d, 0),
            (-half_w, half_d, 0),
            (-ridge, 0, rise),
            (ridge, 0, rise),
        ]
        faces = [
            (0, 1, 5, 4),
            (1, 2, 5),
            (2, 3, 4, 5),
            (3, 0, 4),
            (0, 3, 2, 1),
        ]
        mesh = bpy.data.meshes.new(f"{name}_Mesh")
        mesh.from_pydata(vertices, [], faces)
        mesh.materials.append(dealer.MATERIALS[material])
        mesh.update()
        obj = bpy.data.objects.new(name, mesh)
        obj.location = (x, y, base_z)
        obj.parent = self.root
        obj["lod_layer"] = "main"
        self.collection.objects.link(obj)
        bevel = obj.modifiers.new("Roof_Edge_Bevel", "BEVEL")
        bevel.width = 0.16
        bevel.segments = 2

    def windows(
        self, name: str, x: float, y: float, width: float, depth: float,
        height: float, *, base_z: float = 0.50, floors: int = 3,
        glass: str = "Glass_Dark", frame: str = "Charcoal", all_sides: bool = True,
        sides: tuple[int, ...] | None = None,
    ) -> None:
        """Deep individual window openings, retained even at the far LOD."""
        floors = max(1, min(floors, round(height / 8)))
        floor_h = height / floors
        window_h = min(floor_h * 0.52, 5.5)
        for side in (sides if sides is not None else range(4 if all_sides else 2)):
            front = side < 2
            span = width if front else depth
            columns = max(2, min(7, round(span / 9)))
            spacing = span * 0.77 / columns
            window_w = spacing * 0.72
            outward = -1 if side % 2 == 0 else 1
            for floor in range(floors):
                z = base_z + floor_h * (floor + 0.57)
                for col in range(columns):
                    offset = (col - (columns - 1) / 2) * spacing
                    px = x + (offset if front else outward * (width / 2 + 0.20))
                    py = y + (outward * (depth / 2 + 0.20) if front else offset)
                    def panel(label, w, h, inset, material):
                        self.box(f"{name}-{side}-{floor}-{col}-{label}",
                                 (w, 0.22, h) if front else (0.22, w, h),
                                 (px + (0 if front else outward * inset),
                                  py + (outward * inset if front else 0), z), material)
                    panel("reveal", window_w + 0.85, window_h + 0.85, 0, frame)
                    panel("glass", window_w, window_h, 0.15, glass)
                    # A single broad reflection, rather than tiny noisy mullions.
                    glint_x = px + (-window_w * 0.27 if front else outward * 0.29)
                    glint_y = py + (outward * 0.29 if front else -window_w * 0.27)
                    self.box(f"{name}-reflection", (window_w * 0.18, 0.08, window_h * 0.8)
                             if front else (0.08, window_w * 0.18, window_h * 0.8),
                             (glint_x, glint_y, z + window_h * 0.04), "Glass_Glint", layer="near")
                # Projecting masonry sills separate stories in the silhouette.
                self.box(
                    f"{name}-sill-{side}-{floor}",
                    (span * 0.78, 0.8, 0.42) if front else (0.8, span * 0.78, 0.42),
                    (
                        x if front else x + outward * (width / 2 + 0.18),
                        y + outward * (depth / 2 + 0.18) if front else y,
                        z - window_h / 2 - 0.42,
                    ),
                    "Stone_Trim",
                    layer="near",
                )

    def roof_tiles(self, name, x, y, width, depth, base_z, rise, material):
        """Separate trapezoidal tile courses: no overlapping coplanar roofs."""
        self.box(name + "-eaves", (width, depth, 1.35), (x, y, base_z), "Wood", bevel=0.25)
        ridge = width * 0.28
        for course in range(5):
            t0, t1 = course / 5, (course + 1) / 5
            w0, d0 = width * (1-t0) + ridge * t0, depth * (1-t0)
            w1, d1 = width * (1-t1) + ridge * t1, depth * (1-t1)
            z0 = base_z + 0.65 + rise * t0 + course * 0.18
            z1 = base_z + 0.65 + rise * t1 + course * 0.18
            outer = [(-w0/2,-d0/2), (w0/2,-d0/2), (w0/2,d0/2), (-w0/2,d0/2)]
            inner = [(-w1/2,-d1/2), (w1/2,-d1/2), (w1/2,d1/2), (-w1/2,d1/2)]
            vertices = [(x+px,y+py,z0) for px,py in outer]
            vertices += [(x+px,y+py,z1) for px,py in inner]
            vertices += [(x+px,y+py,z0-0.40) for px,py in outer]
            faces = []
            for i in range(4):
                j = (i+1) % 4
                if course == 4 and i in (1,3):
                    faces.append((i,j,4+i))
                else:
                    faces.append((i,j,4+j,4+i))
                faces.append((i,8+i,8+j,j))
            mesh = bpy.data.meshes.new(name + "-tiles")
            mesh.from_pydata(vertices, [], faces)
            mesh.materials.append(dealer.MATERIALS[material])
            mesh.update()
            obj = bpy.data.objects.new(name + f"-course-{course}", mesh)
            obj.parent = self.root
            obj["lod_layer"] = "main"
            self.collection.objects.link(obj)
        self.box(name + "-ridge", (ridge + 0.5, 1.3, 0.9),
                 (x, y, base_z + rise + 1.5), material, bevel=0.35)

    def planter(self, name, x, y, width=9, depth=3):
        self.box(name + "-stone", (width, depth, 1.3), (x, y, 1.1), "Stone_Trim", bevel=0.35)
        self.box(name + "-hedge", (width - 0.6, depth - 0.5, 1.8), (x, y, 2.2), "Hedge", bevel=0.65)
        for i in range(3):
            self.box(name + f"-flowers-{i}", (1.0, 0.9, 0.6),
                     (x + (i - 1) * width * 0.26, y - depth * 0.15, 3.2),
                     "Flower_Coral" if i % 2 else "Flower_Gold", bevel=0.28, layer="props")

    def sign(self, name, text, x, y, z, width, height, accent="Brand_Blue"):
        self.box(name + "-frame", (width + 0.8, 0.75, height + 0.7),
                 (x, y, z), "Stone_Trim", bevel=0.22)
        self.box(name + "-board", (width, 0.2, height), (x, y - 0.48, z), accent, bevel=0.12)
        curve = bpy.data.curves.new(name + "-letters", "FONT")
        curve.body = text
        curve.align_x = "CENTER"
        curve.align_y = "CENTER"
        curve.size = min(height * 0.68, width / max(1, len(text)) * 1.25)
        curve.extrude = 0.025
        curve.resolution_u = 2
        curve.materials.append(dealer.MATERIALS["Warm_White"])
        obj = bpy.data.objects.new(name + "-letters", curve)
        obj.location = (x, y - 0.61, z)
        obj.rotation_euler = (math.pi / 2, 0, 0)
        obj.parent = self.root
        obj["lod_layer"] = "near"
        self.collection.objects.link(obj)

    def awning(self, name, x, y, z, width, accent="Awning_Red", depth=4.5):
        stripes = max(4, round(width / 2.2))
        for i in range(stripes):
            px = x + (i - (stripes - 1) / 2) * width / stripes
            color = accent if i % 2 == 0 else "Warm_White"
            self.box(name + "-stripe", (width / stripes + 0.02, depth, 0.5),
                     (px, y - depth * 0.44, z), color,
                     rotation=(0.16, 0, 0), bevel=0.08)
            self.cylinder(
                name + "-scallop",
                width / stripes * 0.50,
                0.5,
                (px, y - depth * 0.93, z - 0.44),
                color,
                vertices=12,
                rotation=(math.pi / 2, 0, 0),
            ).scale.y = 0.78

    def shopfront(self, name, x, y, width, height, accent="Brand_Blue"):
        self.box(name + "-reveal", (width, 0.6, height), (x, y, 0.7 + height / 2), "Charcoal")
        for i in range(5):
            px = x + (i - 2) * width / 5
            self.box(name + "-glass", (width / 5 - 0.65, 0.18, height - 0.9),
                     (px, y - 0.4, 1.0 + height / 2), "Glass_Cyan")
            self.box(name + "-reflection", (width / 5 * 0.28, 0.1, height * 0.72),
                     (px - width / 5 * 0.22, y - 0.52, 1.25 + height / 2), "Glass_Glint", layer="near")
        self.slab(name + "-step", x, y - 1, 0.5, width + 1, 3, 0.4, 1.4, "Stone_Trim")
        self.porte_cochere(x, y - 0.6, width * 0.22, height - 1.65, accent)
        self.awning(name + "-awning", x, y - 0.5, height + 1.5, width + 1.2, accent, depth=3)

    def garage_door(self, name, x, y, width, height, accent="Brand_Blue"):
        self.box(name + "-recess", (width + 1.2, 0.7, height + 1),
                 (x, y, 0.6 + height / 2), "Charcoal", bevel=0.15)
        self.box(name + "-shutter", (width, 0.18, height),
                 (x, y - 0.48, 0.6 + height / 2), "Roller_Door")
        for i in range(1, 7):
            self.box(name + "-rib", (width - 0.3, 0.16, 0.18),
                     (x, y - 0.61, 0.6 + height * i / 7), "Metal", layer="near")
        self.box(name + "-lintel", (width + 2, 1.0, 1.2),
                 (x, y - 0.15, height + 1.35), accent, bevel=0.2)
        for side in (-1, 1):
            self.box(name + "-bollard", (0.65, 0.65, 2.6),
                     (x + side * (width / 2 + 0.45), y - 1.5, 1.8), "Safety_Yellow", bevel=0.16, layer="props")

    def mass(
        self,
        name: str,
        x: float,
        y: float,
        width: float,
        depth: float,
        height: float,
        *,
        wall: str = "Facade_White",
        glass: str = "Glass_Dark",
        floors: int | None = None,
        cap: str = "Charcoal",
        windowed: bool = True,
        side_windows: bool = True,
        roof: bool = True,
    ) -> None:
        base_z = 0.50
        r = min(width, depth) * 0.115
        self.slab(name, x, y, base_z, width, depth, height, r, wall)
        self.slab(name + "-skirt", x, y, base_z, width + 0.6, depth + 0.6, 1.6, r + 0.3, "Stone_Trim")
        self.slab(name + "-drip", x, y, base_z + height - 1.25, width + 0.5, depth + 0.5, 1, r, "Glass_Dark")
        self.slab(name + "-cap", x, y, base_z + height - 0.38, width + 1.2, depth + 1.2, 1.33, r + 0.6, cap)
        if roof and name not in NO_ROOF_KIT and not name.endswith("-street-podium"):
            trim = "Stone_Trim" if cap in {"Charcoal", "Roof_Charcoal", "Metal"} else cap
            self.roof_kit(name, x, y, width, depth, base_z + height + 0.95, trim)
        if windowed:
            self.windows(
                f"{name}-facade",
                x,
                y,
                width,
                depth,
                height,
                base_z=base_z,
                floors=floors or max(1, round(height / 10)),
                glass=glass,
                frame=cap,
            )
        elif side_windows:
            # Custom storefronts face the road; rear and side clerestories
            # keep the architecture legible from all four map orientations.
            self.windows(name + "-clerestory", x, y, width, depth, height * 0.34,
                         base_z=0.5 + height * 0.49, floors=1, glass=glass,
                         frame="Stone_Trim", sides=(1, 2, 3))

    def entrance(self, name: str, x: float, y: float, width: float, height: float, accent: str) -> None:
        self.box(name, (width, 0.38, height), (x, y, 0.50 + height / 2), "Glass_Cyan", bevel=0.08, layer="near")
        self.box(f"{name}-canopy", (width + 2.2, 4.0, 0.55), (x, y - 1.55, 0.50 + height + 0.30), accent, bevel=0.12, layer="near")
        for side in (-1, 1):
            self.box(f"{name}-post-{side}", (0.34, 0.34, height + 0.4), (x + side * (width / 2 + 0.35), y - 0.3, 0.50 + height / 2), accent, bevel=0.05, layer="near")

    def forecourt(self, y, positions, start=0):
        # The central footpath and west driveway also carry the animated
        # pedestrians and incoming vehicles in StoreDioramaView.
        for i, x in enumerate(positions):
            self.slab("bay", x, y, 0.51, 6.3, 10.6, 0.12, 1, "Asphalt_Light")
            for side in (-1, 1):
                self.box("marking", (0.23, 9.6, 0.06), (x + side * 2.94, y, 0.67), "Parking_White", layer="near")
            self.box("stop", (3.4, 0.6, 0.4), (x, y + 4.65, 0.84), "Concrete_Light", layer="near")
            self.car("display", x, y, i + start, scale=1.7, suv=i % 4 == 1)

    def walkway(self, end):
        length = self.depth / 2 + end
        self.slab("walk", 0, end - length / 2, 0.5, 5.4, length, 0.16, 1.25, "Concrete_Warm")
        for i in range(int(length / 4)):
            self.box("paving-joint", (5, 0.12, 0.04), (0, end - 2 - 4 * i, 0.67), "Concrete_Mid", layer="near")
        for x in (-4.5, 4):
            self.nobori("welcome", x, -self.depth / 2 + 1.2, "Brand_Orange" if x < 0 else "Brand_Blue")

    def parking_row(self, name: str, count: int, y: float, span: float, *, start: int = 0, rotation: float = math.radians(90), scale: float = 1.55) -> None:
        if count == 1:
            xs = [0.0]
        else:
            xs = [-span / 2 + span * i / (count - 1) for i in range(count)]
        bay_w = min(8.8, span / max(1, count - 1) * 0.86) if count > 1 else 9
        pad_w = span + bay_w + 1
        self.slab(name + "-drive", 0, y, 0.51, pad_w, 10.8, 0.11, 2.4, "Asphalt_Light")
        for index, x in enumerate(xs):
            for side in (-1, 1):
                self.box(name + "-bay-line", (0.22, 9.4, 0.035), (x + side * bay_w / 2, y, 0.65), "Parking_White", layer="near")
            self.box(name + "-wheel-stop", (bay_w * 0.62, 0.55, 0.3), (x, y + 4.1, 0.81), "Stone_Trim", bevel=0.08, layer="near")
            self.car(
                f"{name}-{index}", x, y, start + index, rotation=rotation, scale=min(scale * 1.15, 1.77), suv=index % 4 == 1
            )


def build_house(b, name, x, y, width, depth, height, *, wall, roof, modern=False, gabled=False):
    if modern:
        # A two-volume modern villa: a wide ground floor carrying a smaller,
        # offset upper box with a cantilevered roof and an open sun terrace.
        low_h = height * 0.56
        b.mass(name, x, y, width, depth, low_h, wall=wall, cap="Warm_White",
               windowed=False, side_windows=False, roof=False)
        b.windows(name, x, y, width, depth, low_h, floors=1, glass="Glass_Cyan", frame="Charcoal")
        top = 0.5 + low_h + 0.95
        b.slab(name + "-terrace-deck", x, y, top, width - 0.6, depth - 0.6, 0.3, depth * 0.12, "Wood")
        uw, ud, uh = width * 0.58, depth * 0.72, height * 0.44
        ux, uy = x - width * 0.19, y + depth * 0.11
        upper_wall = "Facade_Sand" if wall == "Facade_White" else "Facade_White"
        b.slab(name + "-upper", ux, uy, top, uw, ud, uh, uw * 0.13, upper_wall)
        b.box(name + "-upper-glass", (uw * 0.80, 0.3, uh * 0.66), (ux, uy - ud / 2 - 0.12, top + uh * 0.48), "Glass_Cyan")
        for i in range(4):
            b.box(name + "-upper-mullion", (0.3, 0.42, uh * 0.66),
                  (ux - uw * 0.40 + i * uw * 0.80 / 3, uy - ud / 2 - 0.2, top + uh * 0.48), "Charcoal", layer="near")
        b.box(name + "-upper-glass-side", (0.3, ud * 0.58, uh * 0.58), (ux + uw / 2 + 0.12, uy, top + uh * 0.48), "Glass_Cyan")
        b.slab(name + "-roof", ux, uy, top + uh, uw + 3.4, ud + 3.4, 1, uw * 0.18, "Warm_White")
        b.slab(name + "-roof-deck", ux, uy, top + uh + 1, uw + 1.6, ud + 1.6, 0.25, uw * 0.16, "Roof_Deck")
        b.solar_array(name + "-solar", ux, uy, top + uh + 1.0, columns=3, scale=min(1.25, uw / 14))
        # Timber slat screen beside the entrance.
        for i in range(6):
            b.box(name + "-slat", (0.5, 0.5, low_h * 0.84),
                  (x - width * 0.42 + i * 1.5, y - depth / 2 - 0.35, 0.6 + low_h * 0.44), "Wood", layer="near")
        # Sun terrace: glass balustrade, parasol, loungers and a planter.
        b.box(name + "-terrace-rail", (width, 0.3, 1.9), (x, y - depth / 2 + 0.3, top + 1.2), "Glass_Glint", layer="near")
        b.box(name + "-terrace-rail-side", (0.3, depth, 1.9), (x + width / 2 - 0.3, y, top + 1.2), "Glass_Glint", layer="near")
        tx, ty = x + width * 0.31, y - depth * 0.14
        b.parasol(tx, ty, top + 0.3, 4.6, "Awning_Red")
        for dx in (-2.4, 2.4):
            b.box(name + "-lounger", (1.9, 4.6, 0.6), (tx + dx, ty - 0.5, top + 0.7), "Warm_White", bevel=0.15, layer="props")
            b.box(name + "-lounger-head", (1.9, 1.3, 0.5), (tx + dx, ty + 1.5, top + 1.1), "Warm_White",
                  rotation=(0.5, 0, 0), layer="props")
        b.box(name + "-terrace-planter", (width * 0.26, 2.2, 1.5), (tx, y + depth * 0.36, top + 0.9), "Stone_Trim", bevel=0.2)
        b.box(name + "-terrace-hedge", (width * 0.24, 1.7, 1.6), (tx, y + depth * 0.36, top + 2.1), "Hedge", bevel=0.5, layer="props")
        b.planter(name + "-garden", x, y + depth / 2 - 2, width * 0.4)
    else:
        b.mass(name, x, y, width, depth, height, wall=wall, cap="Stone_Trim",
               windowed=False, side_windows=False, roof=False)
        b.windows(name, x, y, width, depth, height, floors=2 if height > 17 else 1,
                  glass="Glass_Dark", frame="Warm_White")
        if gabled:
            b.gable(name, x, y, width + 3, depth + 3, height + 1.1, depth * 0.4, roof)
        else:
            b.roof_tiles(name, x, y, width + 3.6, depth + 3.6, height + 1.1, depth * 0.34, roof)
        # A projecting wing with a front-facing gable and a round attic light.
        bx, by = x + width * 0.27, y - depth * 0.5
        bw = width * 0.34
        if gabled:
            b.slab("cross-wing", bx, by, 0.5, bw, 12, height, 1.7, wall)
            b.wedge("half-gable", bx - bw / 4, by + 2, bw / 2, 16, height + 0.5, 7, wall, axis="x")
            b.wedge("half-gable", bx + bw / 4, by + 2, bw / 2, 16, height + 0.5, 7, wall, axis="x", high=-1)
            for side in (-1, 1):
                b.box(
                    "barge",
                    (math.hypot(bw / 2, 7) + 2, 18, 1.2),
                    (bx + side * bw / 4, by + 2, height + 4.26),
                    roof,
                    rotation=(0, side * math.atan2(7, bw / 2), 0),
                    bevel=0.24,
                )
            b.cylinder("attic", 1.5, 0.6, (bx, by - 6.1, height + 2.4), "Glass_Dark", rotation=(math.pi / 2, 0, 0))
            b.hoop("attic-trim", bx, by - 6.42, height + 2.4, 1.5, 0.34, "Warm_White")
            for z in (5.8, height - 4.2):
                b.slab("bay", bx, by - 5.2, z - 2.5, bw * 0.68, 4, 5, 1.8, "Glass_Cyan")
                b.slab("sill", bx, by - 5.2, z - 3, bw * 0.75, 4.5, 0.65, 2, "Warm_White")
                b.awning("shade", bx, by - 6, z + 3, bw * 0.75, roof, depth=2.5)
        else:
            r = width * 0.157
            b.rotunda(bx, by + 0.5, r, height - 1, roof, floors=2)
            b.lathe(
                "turret",
                bx,
                by + 0.5,
                height + 1.3,
                [(r + 1.35, 0), (r + 1.35, 0.65), (r * 0.8, 2.4), (0.36, r * 1.95)],
                roof,
            )
            b.dome("weathervane", bx, by + 0.5, height + 1.5 + r * 1.95, 0.8, "Flower_Gold", squash=1.25)
        # A projecting front gable and shaded porch give each home a face.
        porch_w = width * 0.30
        porch_y = y - depth / 2 - 1.3
        b.box(name + "-porch", (porch_w, 5.5, 0.5), (x, porch_y, 0.9), "Stone_Trim", bevel=0.15)
        b.gable(name + "-porch-gable", x, porch_y, porch_w + 1, 5.8, 8, 3.5, roof)
        for side in (-1, 1):
            b.box(name + "-porch-post", (0.7, 0.7, 7), (x + side * porch_w * 0.43, porch_y - 2, 4.4), "Warm_White", bevel=0.14)
        cx = x - width * 0.28
        chimney_top = height + depth * 0.42 + 2
        b.box("chimney", (4, 4, chimney_top - height), (cx, y + 2, (height + chimney_top) / 2), "Facade_Brick", bevel=0.34)
        b.box("coping", (5.2, 5.2, 1), (cx, y + 2, chimney_top), "Stone_Trim", bevel=0.22)
        b.cylinder("flue", 1.48, 1.6, (cx, y + 2, chimney_top + 1), "Roof_Charcoal")
        b.border(x - width * 0.29, by - 2, width * 0.32, 3.5)
        if height > 17:
            by = y - depth / 2 - 1.5
            b.box(name + "-balcony", (width * 0.46, 3.0, 0.5), (x - width * 0.18, by, height * 0.52), "Stone_Trim", bevel=0.1)
            b.box(name + "-balcony-rail", (width * 0.46, 0.3, 2.0), (x - width * 0.18, by - 1.35, height * 0.52 + 1.2), "Warm_White", layer="near")
            for side in (-1, 1):
                b.box(name + "-balcony-end", (0.3, 3.0, 2.0),
                      (x - width * 0.18 + side * width * 0.23, by, height * 0.52 + 1.2), "Warm_White", layer="near")
        b.box(name + "-ac", (2.6, 1.3, 2.0), (x + width / 2 + 0.9, y + depth * 0.2, 1.7), "Warm_White", bevel=0.1, layer="props")
        b.box(name + "-ac-grill", (0.12, 1.0, 1.4), (x + width / 2 + 2.25, y + depth * 0.2, 1.7), "Metal", layer="props")
    b.box(name + "-door", (3.2, 0.5, 5.8), (x, y - depth / 2 - 0.35, 3.5), "Wood", bevel=0.2)
    b.box(name + "-door-light", (1.8, 0.16, 2.2), (x, y - depth / 2 - 0.68, 4.5), "Glass_Glint")


def build_residential(spec):
    b = Builder(spec)
    b.lot("Lawn")
    if spec.variant < 4:
        palettes = [("Facade_White", "Roof_Orange"), ("Facade_Sand", "Roof_Red"),
                    ("Facade_White", "Roof_Copper"), ("Facade_Sage", "Roof_Blue")]
        wall, roof = palettes[spec.variant]
        main_y, side_y = [(8, 16), (12, 10), (9, 14), (10, 10)][spec.variant]
        build_house(
            b,
            "home-main",
            -17,
            main_y,
            35,
            36,
            19 if spec.variant != 2 else 22,
            wall=wall,
            roof=roof,
            modern=spec.variant == 2,
            gabled=spec.variant in (1, 3),
        )
        build_house(
            b,
            "home-neighbour",
            22,
            side_y,
            27,
            29,
            15,
            wall="Facade_White" if spec.variant % 2 else "Facade_Sage",
            roof="Roof_Blue" if spec.variant % 2 else "Roof_Red",
            gabled=spec.variant in (0, 3),
        )
        for x, end in ((-17, main_y - 21), (22, side_y - 17)):
            for i in range(6):
                b.slab("pavers", x, -36 + (end + 36) * i / 6, 0.5, 4.8, (end + 36) / 6 - 0.36, 0.27, 0.7, "Concrete_Warm")
        b.slab("driveway", 0, -30, 0.5, 21, 19, 0.13, 2.6, "Concrete_Mid")
        if spec.variant == 2:
            b.car("driveway", 0, -28, 3, scale=1.9)
            b.slab("carport", 0, -28, 8, 17, 14, 0.9, 3, "Roof_Copper")
            for px in (-7, 7):
                b.cylinder("post", 0.45, 7.5, (px, -25, 4.25), "Wood")
        else:
            b.parking_row("driveway", 2, -27, 10, start=spec.variant)
        b.border(3, -16, 18, 4, tall=True)
        if spec.variant in (0, 2):
            b.cypress(-30, -23, 4.4)
            b.cypress(30, -29, 3.5)
        else:
            b.tree("orchard", -28, -22, 2.45)
            b.slab("sandpit", 29, -26, 0.5, 9, 9, 1, 4.4, "Wood")
            b.cylinder("sand", 3.9, 0.15, (29, -26, 1.56), "Facade_Sand")
        b.border(29, -35, 14, 3)
        b.tree("garden-tree", 31, -16, 1.7)
        b.border(-27, -34, 14, 3.6)
        b.planter("side-hedge", 23, 34, 23, 3)
        for x in (-37, 37):
            b.box("garden-wall", (1.0, 68, 1.7), (x, 0, 1.4), "Stone_Trim", bevel=0.18)
        b.picket_fence("front-fence", -38.2, -36, 36, gap=(-20, 25))
        b.box("mailbox-post", (0.4, 0.4, 3.0), (17, -37.6, 1.9), "Wood", layer="props")
        b.box("mailbox", (1.6, 1.1, 1.2), (17, -37.6, 3.7), "Beacon_Red", bevel=0.2, layer="props")
        # Vegetable patch and a small shed behind the neighbour's house.
        b.box("veg-bed", (12, 6, 0.5), (-6, 34, 0.85), "Wood", bevel=0.1)
        for i in range(4):
            b.box(f"veg-row-{i}", (2.0, 5.0, 0.7), (-10.5 + i * 3, 34, 1.2), "Leaf_Light" if i % 2 else "Hedge", bevel=0.3, layer="props")
        b.box("shed", (7, 6, 5.5), (8, 34, 3.2), "Wood", bevel=0.15)
        b.gable("shed-roof", 8, 34, 8, 7, 6.0, 2.2, "Roof_Charcoal")
        b.box("shed-door", (2.4, 0.2, 3.8), (8, 30.9, 2.5), "Warm_White", layer="near")
    else:
        b.mass("apartment", -6, 9, 50, 42, 44, wall="Facade_White", floors=5, cap="Roof_Copper")
        b.mass("stair-tower", 24, 13, 15, 34, 48, wall="Facade_Brick", floors=5, cap="Roof_Copper")
        for floor in range(1, 5):
            for x in (-22, -6, 10):
                z = floor * 8.4 + 0.8
                b.box("balcony-slab", (11, 4.5, 0.65), (x, -14, z), "Stone_Trim", bevel=0.12)
                b.box("balcony-rail", (11, 0.6, 2), (x, -16, z + 1.2), "Warm_White", bevel=0.12)
                b.box("balcony-green", (4, 1.2, 1.5), (x - 2, -15, z + 1.5), "Hedge", bevel=0.4, layer="props")
        b.rotunda(24, -2, 7.6, 46, "Roof_Copper", floors=5)
        b.border(-24, -20, 17, 4, tall=True)
        b.rooftop("apartment-hvac", 0, 12, 46, scale=1.3)
        b.parking_row("apartment-cars", 4, -29, 49, start=3, scale=1.4)
        b.entrance("apartment-entry", -6, -12.6, 9, 7, "Roof_Copper")
        b.box("bike-shed-roof", (12, 5, 0.4), (27, -17, 5.2), "Metal", rotation=(0.12, 0, 0))
        for px in (22, 32):
            b.box("bike-shed-post", (0.4, 0.4, 4.6), (px, -15, 2.8), "Metal", layer="near")
        for i in range(4):
            b.box(f"bike-{i}", (0.3, 2.6, 1.6), (23 + i * 2.6, -17, 1.4), "Brand_Blue" if i % 2 else "Beacon_Red", layer="props")
        b.lamp_post("apartment-lamp", -36, -20, 13)
    b.tree("tree-west", -33, 32, 1.6)
    return b


def build_luxury(spec: AssetSpec) -> Builder:
    b = Builder(spec)
    b.lot("Lawn", accent="Warm_White")
    if spec.variant == 0:
        b.mass("courtyard-west", -20, 8, 28, 52, 30, wall="Facade_White", glass="Glass_Cyan", floors=4, cap="Roof_Copper")
        b.mass("courtyard-east", 20, 8, 28, 52, 30, wall="Facade_Sand", glass="Glass_Dark", floors=4, cap="Roof_Copper")
        b.mass("courtyard-bridge", 0, 24, 22, 18, 20, wall="Facade_White", glass="Glass_Cyan", floors=2, cap="Roof_Copper")
        b.slab("rill", 0, 0, 0.5, 10, 26, 0.25, 5, "Pool_Tile")
        b.rotunda(0, 17, 6, 21, "Roof_Copper", floors=2)
        for x in (-20, 20):
            b.rotunda(x, -15, 9, 18, "Roof_Copper", floors=2)
            b.cypress(x * 0.56, -23, 3.3)
        b.roof_tiles("courtyard-west-roof", -20, 8, 30, 54, 31.6, 11, "Roof_Copper")
        b.roof_tiles("courtyard-east-roof", 20, 8, 30, 54, 31.6, 11, "Roof_Orange")
        for i, y in enumerate((-12, 12)):
            b.cylinder(f"courtyard-fountain-{i}", 2.4, 1.2, (0, y * 0.4, 1.3), "Stone_Trim", vertices=14, layer="near")
    elif spec.variant == 1:
        build_house(b, "garage-villa", -8, 8, 56, 48, 34, wall="Facade_White", roof="Roof_Charcoal", modern=True)
        b.mass("carport", 12, -12, 33, 17, 12, wall="Wood", cap="Warm_White", windowed=False, side_windows=False, roof=False)
        for x in (5, 19):
            b.garage_door("garage", x, -20.8, 11, 8, "Wood")
        b.parking_row("garage-cars", 3, -28, 35, start=0)
    elif spec.variant == 2:
        build_house(b, "pool-villa", -14, 10, 46, 48, 32, wall="Facade_White", roof="Roof_Copper", modern=True)
        for z, w, d, mat in ((0.5, 28, 44, "Wood"), (0.8, 25, 41, "Warm_White"), (1, 23, 39, "Pool_Tile")):
            b.slab("pool", 24, 6, z, w, d, 0.32, 10, mat, segments=7)
        for i in range(4):
            b.slab("ripple", 23 + i % 2 * 4, 14 - i * 2.2, 1.32, 6, 0.65, 0.07, 0.3, "Glass_Glint")
        b.parasol(25, -21, 0.5, 6, "Roof_Copper")
        for x in (21, 29):
            b.slab("sunbed", x, -26, 0.5, 3.8, 10, 1.1, 1.8, "Warm_White")
        b.parking_row("pool-cars", 2, -28, 18, start=4)
    else:
        b.mass("terrace-villa-low", 0, 8, 62, 50, 26, wall="Facade_Sand", glass="Glass_Cyan", floors=3, cap="Charcoal")
        b.mass("terrace-villa-high", -10, 12, 40, 34, 42, wall="Facade_White", glass="Glass_Dark", floors=6, cap="Roof_Copper")
        b.rotunda(18, -10, 11, 26, "Roof_Copper", floors=3)
        for level in (28, 34, 40):
            b.box(f"terrace-{level}", (46, 5.5, 0.52), (-5, -8.5, level), "Concrete_Light", bevel=0.12, layer="near")
        b.parking_row("terrace-cars", 3, -28, 34, start=2)
    for side in (-1, 1):
        b.border(side * 29, -34, 15, 4, tall=True)
        b.cypress(side * 33, -24, 3.6)
    b.slab("entry-path", 0, -35.5, 0.5, 34, 8, 0.15, 2, "Concrete_Warm")
    return b


def build_dealer_asset(spec):
    b = Builder(spec)
    rival = spec.category == "commercial"
    blue = "Roof_Copper" if rival else "Brand_Blue"
    b.lot("Asphalt", accent=blue)
    w, d, x, y, h = {
        40: (30, 19, -1, 6.2, 13),
        60: (40, 29, -6, 10, 17),
        80: (50, 35, -10, 14, 20),
    }[b.width]
    front = y - d / 2
    # Wraparound picture windows, shade band and a recessed side entrance.
    b.slab("glazed-salon", x, y, 0.5, w, d, h, 0.32 * d, "Glass_Cyan")
    for z, lip, thickness, mat in (
        (0.5, 0.4, 1.7, "Facade_White"),
        (h - 4, 0.36, 1.3, "Glass_Dark"),
        (h - 3, 1.1, 3.6, blue),
        (h + 0.6, 1.2, 0.65, "Warm_White"),
    ):
        b.slab("wraparound-fascia", x, y, z, w + 2 * lip, d + 2 * lip, thickness, 0.32 * d + lip, mat)
    for side in (-1, 1):
        for i in range(5):
            px = x + (i - 2) * w * 0.137
            b.box("mullion", (0.59, 0.68, h - 3), (px, y + side * d / 2, (h - 3) / 2 + 1), "Warm_White")
            b.box("glint", (0.73, 0.17, h - 7), (px + 1, y + side * (d / 2 + 0.08), h / 2 - 1), "Glass_Glint", layer="near")
        for i in (-1, 0, 1):
            b.box("side-pier", (0.62, 0.84, h - 3), (x + side * w / 2, y + i * d * 0.18, (h - 3) / 2 + 1), "Warm_White")
    b.walkway(front - 2)
    b.porte_cochere(0, front, w * 0.32, h - 5.9, "Brand_Orange")
    b.sign("dealer", "MOTORS" if rival else "AUTO CITY", x, front - 1.3, h - 1.15, w * 0.52, 3.2, blue)
    if rival:
        b.barrel("green-vault", x, y, w, d, h + 1.25, 9, blue)
    else:
        b.slab("roof", x, y, h + 1.25, w - 0.5, d - 0.5, 0.34, d * 0.32, "Roof_Deck")
        b.show_car(x - w * 0.09, y - d * 0.12, h + 1.59, w * 0.102)
        b.rooftop("salon-vent", x + w * 0.24, y + d * 0.31, h + 2.48)
    if b.width >= 60:
        b.rotunda(x - w * 0.24, y + d * 0.24, w * 0.205, h + 10, blue, floors=3)
        b.cylinder("penthouse", w * 0.16, 2, (x - w * 0.24, y + d * 0.24, h + 13.4), blue, vertices=24)
        b.antenna("radio", x - w * 0.24, y + d * 0.24, h + 14.4, 8)
        sx = 26 if w == 50 else 21
        b.turntable("spotlight", sx, -6, 0, radius=6)
        if w == 50 and not rival:
            b.barrel("delivery-pavilion", 25, 17, 17, 26, 12, 4, "Brand_Blue", along="y")
            for px in (18, 32):
                for py in (6, 28):
                    b.cylinder("post", 0.63, 11.5, (px, py, 6.25), "Warm_White", vertices=8)
            b.car("delivery", 25, 12, 2)
        else:
            b.border(sx, y + 7, 5.5, 15, tall=True)
    if w == 50:
        b.forecourt(-29, (-25, -16, -7, 7, 16, 25))
        b.forecourt(-16.5, (-25, -16, -7, 7, 16), start=2)
        b.border(-18, 35, 24, 4)
        b.tree("corner", 31, 34, 1.68)
        b.nobori_row("banners", -37, 13, 29, 3)
        b.lamp_post("light", -34, -20, 15)
    elif w == 40:
        b.forecourt(-21, (-15, -7, 7, 15, 23), start=1)
        b.nobori_row("banners", -28, 12, 22, 2)
        b.border(-18, -10, 13, 3.3)
    else:
        b.forecourt(-13, (-7, 7, 14))
        b.nobori("flag", 13, -18.7, "Brand_Orange")
        b.border(16.5, 6, 3.6, 14, tall=True)
    return b


def build_commercial(spec):
    if spec.variant == 0:
        return build_dealer_asset(spec)
    b = Builder(spec)
    b.lot("Asphalt", accent="Stone_Trim")
    if spec.variant == 1:
        b.mass("fuel-shop", 12, 19, 45, 30, 17, wall="Facade_White", cap="Brand_Orange", windowed=False)
        b.shopfront("fuel-market", 12, 3.7, 36, 8, "Brand_Blue")
        for z, w, d, h, mat in (
            (12.7, 57, 27, 2.8, "Brand_Orange"),
            (15.5, 57.5, 27.5, 0.7, "Warm_White"),
            (16.2, 54, 24, 0.4, "Brand_Blue"),
        ):
            b.slab("fuel-canopy", -8, -16, z, w, d, h, d * 0.32, mat)
        b.lathe("fuel-drop", -8, -16, 16.6, [(3, 0), (5.2, 1.4), (6.2, 4.8), (5.9, 7.4), (0.25, 17)], "Brand_Orange")
        b.dome("gloss", -9, -21.4, 24, 1.5, "Warm_White", squash=1.65)
        b.car("refuel", 2, -15, 4, scale=1.7)
        b.tree("service-tree", -27, 25, 2.55)
        b.border(-24, 12, 17, 5, tall=True)
        for x in (-31, 12):
            b.box("fuel-column", (1.2, 1.2, 12), (x, -16, 6.6), "Warm_White", bevel=0.22)
        for x in (-24, -6, 10):
            b.slab("pump-island", x, -15, 0.5, 6, 10, 0.7, 2.95, "Stone_Trim")
            b.box("pump", (2.7, 2.3, 4.8), (x, -15, 3.5), "Warm_White", bevel=0.4)
            b.box("pump-head", (3, 2.5, 1.3), (x, -15, 5.5), "Brand_Orange", bevel=0.22)
            b.box("pump-display", (1.7, 0.15, 1.4), (x, -16.25, 4.2), "Glass_Dark", layer="near")
            b.box("pump-hose", (0.4, 0.6, 3.4), (x + 1.8, -15, 3.1), "Tire", bevel=0.18, layer="near")
        b.box("fuel-pylon", (2, 2, 22), (33, -24, 11.5), "Stone_Trim", bevel=0.22)
        b.sign("fuel-brand", "FUEL", 33, -24, 21, 10, 6, "Brand_Orange")
        b.car("fuel-car", -16, -17, 0, rotation=0)
        for px in (-22, 6):
            b.slab("fuel-canopy-light", px, -16, 12.5, 2, 14, 0.25, 0.9, "Light_Emissive", layer="near")
        b.box("fuel-price-board", (9, 1.2, 9), (33, -24, 9), "Warm_White", bevel=0.25)
        for i in range(3):
            b.box(f"fuel-price-row-{i}", (7.6, 1.3, 1.6), (33, -24, 6.4 + i * 2.6), ("Beacon_Red", "Safety_Yellow", "Industrial_Green")[i], layer="near")
        b.vending("fuel-vending", 31, 2.6, "Beacon_Red")
        b.tyre_stack("fuel-tyres", 36, 22, 3)
    elif spec.variant == 3:
        b.mass("cafe", -4, 13, 57, 38, 20, wall="Facade_Brick", cap="Stone_Trim", windowed=False)
        b.roof_tiles("cafe-roof", -4, 13, 60, 41, 21.5, 11, "Roof_Orange")
        b.shopfront("cafe-windows", -4, -6.4, 46, 8.5, "Awning_Red")
        b.sign("cafe-sign", "CAFE", -4, -7.1, 16, 19, 4, "Roof_Copper")
        b.slab("patio", -4, -16, 0.5, 58, 15, 0.35, 6, "Concrete_Warm")
        b.rotunda(22, 3, 8.5, 19, "Roof_Orange", floors=2)
        b.cylinder("saucer", 10.5, 1, (22, 3, 22), "Warm_White", vertices=24)
        b.hoop("handle", 29, 3, 28, 3.3, 1.25, "Awning_Red")
        b.lathe("espresso", 22, 3, 22.5, [(4, 0), (5.2, 1), (6.6, 4), (7.2, 10)], "Awning_Red", segments=24)
        b.cylinder("rim", 7.4, 0.78, (22, 3, 32.7), "Warm_White", vertices=24)
        b.cylinder("coffee", 6.5, 0.2, (22, 3, 33.2), "Wood", vertices=24)
        for px in (-24, 10):
            b.parasol(px, -17, 0.86, 6.8, "Awning_Red")
        for x in (-24, -7, 10):
            b.cylinder("cafe-table", 2.6, 0.45, (x, -17, 3.5), "Wood")
            b.cylinder("table-foot", 0.4, 2.5, (x, -17, 2), "Charcoal", vertices=8)
            for dx in (-3.8, 3.8):
                b.box("cafe-chair", (2.1, 2.1, 1.7), (x + dx, -17, 1.5), "Wood", bevel=0.4, layer="props")
        b.tree("terrace-tree", 28, -22, 2.45)
        b.border(-29, -31, 11, 5, tall=True)
        b.parking_row("cafe-cars", 3, -30, 29, start=3, scale=1.45)
        b.border(33, 13, 4, 13, tall=True)
    elif spec.variant == 6:
        b.mass("mall", 0, 20, 159, 112, 32, wall="Facade_White", cap="Roof_Copper", floors=3)
        b.mass("mall-atrium", 0, -15, 52, 50, 49, wall="Facade_Sand", cap="Roof_Copper", floors=4)
        b.barrel("atrium", 0, -15, 55, 53, 50.45, 13, "Glass_Cyan", along="y")
        b.tote(0, -15, 63, 1.9, "Brand_Orange")
        for x in (-32, 32):
            b.rotunda(x, -31, 16, 28, "Roof_Copper", floors=2)
            b.border(x, -49, 24, 4, tall=True)
        for x, accent in [(-55, "Awning_Red"), (0, "Brand_Blue"), (55, "Roof_Copper")]:
            b.shopfront("mall-store", x, -40.4 if x == 0 else -36.4, 40, 14, accent)
        b.sign("mall-sign", "CITY MARKET", 0, -41.1, 36, 43, 6, "Roof_Copper")
        for dx in (-48, 48):
            b.cylinder("mall-dome-drum", 15, 3.0, (dx, 30, 34.8), "Stone_Trim", vertices=24)
            b.dome("mall-dome", dx, 30, 36.2, 14, "Glass_Cyan", squash=0.62)
            b.cylinder("mall-dome-finial", 0.6, 4, (dx, 30, 46.5), "Roof_Copper", vertices=8, layer="near")
        b.nobori_row("mall-banners", -86, -70, 70, 9)
        for lx in (-70, -23, 23, 70):
            b.lamp_post(f"mall-lamp-{lx}", lx, -68, 17)
        b.parking_row("mall-front", 10, -76, 138, start=0, scale=1.5)
        b.parking_row("mall-middle", 10, -60, 138, start=4, scale=1.5)
        for x in (-81, 81):
            b.tree("mall-tree", x, 74, 2)
            b.planter("mall-planter", x, -12, 5, 30)
    else:
        height = 19 if spec.variant == 2 else 30 if spec.variant == 4 else 23
        accent = "Brand_Blue" if spec.variant == 2 else "Roof_Copper" if spec.variant == 4 else "Brand_Orange"
        b.mass(
            "retail-hall",
            0,
            12,
            65,
            43,
            height,
            wall="Facade_White" if spec.variant != 5 else "Facade_Teal",
            cap=accent,
            windowed=False,
            side_windows=spec.variant != 4,
        )
        b.shopfront("retail", 0, -9.8, 58, 10, accent)
        b.sign("retail-brand", "MART" if spec.variant == 2 else "CITY SHOPS" if spec.variant == 4 else "MOTOR PARTS", 0, -10.4, 16, 39, 4.4, accent)
        if spec.variant == 4:
            b.windows("upper-shops", 0, 12, 65, 43, 12, base_z=18, floors=1, frame="Warm_White")
            b.barrel("arcade", 0, 12, 67, 45, 31.45, 10, accent)
            b.tote(-4, 12, 41, 1.32, "Brand_Orange")
            b.tote(9, 9, 41, 0.86, "Awning_Red")
            for x in (-25, 25):
                b.rotunda(x, -7, 7, 24, accent, floors=2)
        else:
            b.roof_kit("retail-hall", 0, 12, 65, 43, 0.5 + height + 0.95, accent)
            if spec.variant == 2:
                b.rotunda(23, -4, 9.8, 23, "Brand_Blue", floors=2)
                b.cylinder("clock-rim", 7.4, 2.5, (23, -6, 31), "Brand_Orange", rotation=(math.pi / 2, 0, 0))
                b.cylinder("clock", 6.4, 2.8, (23, -6, 31), "Warm_White", rotation=(math.pi / 2, 0, 0))
                b.box("minute", (1, 0.45, 5.5), (23, -7.53, 33.25), "Brand_Blue_Dark")
                b.box("hour", (4.2, 0.45, 1), (24.7, -7.56, 30), "Brand_Blue_Dark", rotation=(0, 0.53, 0))
                b.sign("open", "24H", -20, -10.6, 16, 10, 4.6, "Brand_Orange")
                for z, mat in ((18.5, "Brand_Orange"), (20.4, "Brand_Blue")):
                    b.slab("stripe", 0, 12, z, 67, 45, 1.85, 6, mat)
            else:
                b.tire_sign(1, 10, 25.7, 11.5)
                b.rotunda(-24, -6, 8, 18, accent, floors=2)
                for x in (22, 26, 30):
                    b.tyre_stack("stock", x, -16, 5)
        b.parking_row("retail-cars", 5, -29, 51, start=spec.variant, scale=1.48)
        for x in (-15, -10, 10, 15):
            b.cylinder("bollard", 0.55, 2.9, (x, -14, 1.95), "Safety_Yellow", vertices=8)
        b.vending("retail-vending-a", -30.5, -10.6, "Beacon_Red")
        b.vending("retail-vending-b", -27.9, -10.6, "Brand_Blue")
        b.box("retail-pylon-post", (1.2, 1.2, 20), (36, -36, 10.5), "Stone_Trim", bevel=0.18)
        b.box("retail-pylon-board", (6.5, 1.4, 7), (36, -36, 18.5), accent, bevel=0.3)
        b.box("retail-pylon-stripe", (6.6, 1.5, 1.4), (36, -36, 18.5), "Warm_White", layer="near")
        b.lamp_post("retail-lamp", -36, -34, 15)
        b.planter("retail-hedge", -20, 36, 25)
        b.tree("retail-tree", 34, 31, 1.45)
    return b


def add_loading_doors(b, name, count, y, width, height=10, *, center=0, span=None):
    span = span or b.width * 0.60
    for index in range(count):
        x = center - span / 2 + span * index / max(1, count - 1)
        b.garage_door(f"{name}-{index}", x, y, width, height, "Brand_Orange")
        b.box(name + "-dock", (width + 1.2, 3.5, 0.8), (x, y - 1.7, 1), "Concrete_Dark", bevel=0.15)


def build_industrial(spec: AssetSpec) -> Builder:
    b = Builder(spec)
    b.lot("Concrete_Mid", accent="Safety_Yellow")
    if spec.variant == 0:
        b.mass("factory-main", -32, 20, 102, 116, 43, wall="Industrial_Blue", glass="Glass_Dark", floors=2, cap="Charcoal")
        teeth = 5
        for i in range(teeth):
            tx = -32 - 105 / 2 + (i + 0.5) * 105 / teeth
            b.wedge(f"factory-sawtooth-{i}", tx, 20, 105 / teeth, 119, 44.6, 12, "Roof_Blue", high=1, axis="x")
            b.box(f"factory-skylight-{i}", (0.3, 110, 8.5), (tx + 105 / teeth / 2 - 0.25, 20, 50.2), "Glass_Glint", layer="near")
        b.box("factory-roof-fascia", (107, 121, 1.2), (-32, 20, 44.6), "Stone_Trim", bevel=0.2)
        b.mass("factory-admin", 53, -15, 56, 64, 48, wall="Facade_White", glass="Glass_Cyan", floors=6, cap="Brand_Orange")
        add_loading_doors(b, "factory", 4, -38.3, 15, 11, center=-32, span=72)
        for x in (-68, -44, 4):
            b.truck(x, -51, "Brand_Orange")
        for x in (36, 65):
            b.cylinder("silo", 12, 40, (x, 49, 20.5), "Metal", vertices=20)
            b.lathe("silo-hood", x, 49, 40.5, [(13, 0), (13, 1.4), (4, 8)], "Brand_Orange")
            b.cylinder("band", 12.2, 4, (x, 49, 28), "Warm_White", vertices=20)
        b.rotunda(55, -43, 16, 30, "Brand_Orange", floors=3)
        b.border(52, -69, 48, 6, tall=True)
        for x in (-65, -42, -19, 4):
            b.cylinder(f"factory-vent-{x}", 2.6, 9, (x, 66, 49), "Metal", vertices=14, layer="near")
            b.dome(f"factory-vent-cap-{x}", x, 66, 53.6, 3.2, "Brand_Orange", squash=0.4, layer="near")
    elif spec.variant in (1, 2):
        loading = spec.variant == 2
        h = 28 if loading else 32
        b.mass(
            "warehouse-hall",
            0,
            11,
            162,
            46,
            h,
            wall="Industrial_Green" if loading else "Industrial_Blue",
            cap="Charcoal",
            windowed=False,
        )
        if loading:
            for x in (-55, 0, 55):
                b.barrel("hangar", x, 11, 54.7, 48, h + 1.45, 12, "Roof_Copper", along="y")
        else:
            b.gable("warehouse", 0, 11, 165, 49, h + 1.45, 10, "Roof_Blue")
            for x in (-52, 0, 52):
                b.box("roof-light", (28, 10, 0.6), (x, 1, h + 7.65), "Glass_Glint", rotation=(0.387, 0, 0))
        add_loading_doors(b, "loading", 7, -12.3, 13, 11, span=132)
        for i, x in enumerate((-66, -44, -22, 0, 22, 44, 66)):
            if i in ((1, 4) if loading else (0, 2, 3, 6)):
                b.parcel(x, -24, 0.5, 8)
                b.parcel(x + 6, -30, 0.5, 5)
            else:
                b.truck(x, -27, "Brand_Orange" if i % 2 else "Brand_Blue")
            b.sign("dock", str(i + 1), x, -12.9, 18, 6, 5, "Brand_Orange")
        b.slab("dock-canopy", 0, -14, 13.5, 151, 10, 1.3, 4, "Warm_White")
    elif spec.variant == 3:
        b.mass("tank-admin", 0, -50, 94, 48, 38, wall="Industrial_Green", glass="Glass_Dark", floors=4, cap="Charcoal")
        positions = [(-48, 27), (0, 27), (48, 27), (-24, 68), (27, 68)]
        for index, (x, y) in enumerate(positions):
            radius = 16 if index < 3 else 13
            height = 34 if index < 3 else 27
            b.cylinder(f"storage-tank-{index}", radius, height, (x, y, 0.50 + height / 2), "Metal", vertices=20)
            b.cylinder(f"tank-cap-{index}", radius + 0.5, 0.8, (x, y, 0.50 + height), "Brand_Orange", vertices=20, layer="near")
            b.dome(f"tank-dome-{index}", x, y, 0.9 + height, radius - 0.4, "Warm_White", squash=0.28)
            b.cylinder(f"tank-band-{index}", radius + 0.25, 1.4, (x, y, 0.50 + height * 0.45), "Industrial_Blue", vertices=20, layer="near")
            b.box(f"tank-ladder-{index}", (1.4, 0.5, height), (x, y - radius - 0.2, 0.5 + height / 2), "Safety_Yellow", layer="near")
        b.rotunda(43, -48, 14, 31, "Industrial_Blue", floors=3)
        for x in (-62, 66):
            b.truck(x, -62, "Brand_Orange")
        for y in (5, 48):
            for px in (-68, -24, 24, 68):
                b.cylinder("pipe-support", 0.9, 16, (px, y, 8.5), "Industrial_Blue", vertices=8)
            b.box(f"pipe-rack-{y}", (145, 3, 2.6), (0, y, 17), "Safety_Yellow", bevel=0.10, layer="near")
    else:
        b.mass("power-hall", -25, 18, 112, 102, 48, wall="Concrete_Dark", glass="Glass_Gold", floors=5, cap="Roof_Charcoal")
        b.mass("power-annex", 56, -20, 50, 70, 61, wall="Industrial_Blue", glass="Glass_Dark", floors=7, cap="Charcoal")
        for index, (x, y, height) in enumerate(((-56, 51, 98), (10, 55, 116), (61, 48, 88))):
            b.cylinder(f"smokestack-{index}", 7.5, height, (x, y, 0.50 + height / 2), "Facade_Brick", vertices=20)
            b.cylinder(f"smokestack-cap-{index}", 8.2, 4.0, (x, y, height - 4), "Charcoal", vertices=20, layer="near")
            for band in range(4):
                b.cylinder(f"smokestack-band-{index}-{band}", 7.75, 6.0, (x, y, height - 12 - band * 12), 
                           "Beacon_Red" if band % 2 == 0 else "Warm_White", vertices=20)
            b.cylinder(f"smokestack-foot-{index}", 10.5, 6, (x, y, 3.5), "Concrete_Mid", vertices=20)
        add_loading_doors(b, "power", 4, -33.3, 15, 11, center=-25, span=78)
        for x in (-56, -17):
            b.lathe(
                "cooling-tower",
                x,
                -65,
                0.5,
                [(17, 0), (17, 4), (12, 19), (10, 35), (11, 46), (13, 51)],
                "Concrete_Light",
                segments=24,
            )
            b.cylinder("rim", 13.4, 2, (x, -65, 52), "Brand_Orange", vertices=24)
            b.cylinder("vent", 11.8, 0.3, (x, -65, 53.1), "Charcoal", vertices=24)
        b.rotunda(56, -49, 17, 44, "Industrial_Blue", floors=4)
    return b


def tower(b, name, x, y, width, depth, height, *, wall, glass, cap, crown="sign", sign=None):
    """A vertical tower over a low street podium, with a flat service roof.

    The floor plate is constant from the lobby to the crown. Identity comes
    from the facade, balconies and adjacent wings, never a pyramid of tiers.
    """
    podium_h = min(13, height * 0.10)
    glazed = wall in {"Brand_Blue_Dark", "Facade_Teal"}
    residential = "apartment" in name or "residential" in name
    trim = "Metal" if glazed else "Stone_Trim"
    b.mass(name + "-street-podium", x, y - depth * 0.07,
           width * 1.18, depth * 1.16, podium_h,
           wall="Facade_White" if glazed else wall, glass=glass, floors=1,
           cap=trim)
    shaft_h = height - podium_h
    base = podium_h + 0.5
    radius = min(width, depth) * (0.35 if glazed else 0.18)
    floors = max(4, round(shaft_h / 9))
    step = shaft_h / floors
    if glazed:
        # Continuous ribbon windows follow the curved corners; a light spine
        # catches the sun even when the signed elevation faces away.
        b.slab("curtain", x, y, base, width, depth, shaft_h, radius, glass, segments=6)
        for i in range(floors):
            z = base + i * step
            sky = i == round(floors * 0.64)
            b.slab(
                "spandrel",
                x,
                y,
                z,
                width + 0.6,
                depth + 0.6,
                step * (0.68 if sky else 0.25),
                radius + 0.3,
                "Glass_Dark" if sky or i % 4 else wall,
            )
            b.slab("light-shelf", x, y, z, width + 1.4, depth + 1.4, 0.65, radius + 0.7, "Warm_White" if i % 4 else cap)
        for side in (-1, 1):
            b.slab("side-spine", x + side * (width / 2 - 0.7), y, base, 4, 8, shaft_h, 1.9, cap)
            for dx in (-0.18, 0.18):
                b.slab("blade", x + width * dx, y + side * (depth / 2 - 0.55), base, 1.35, 3.4, shaft_h, 0.66, "Warm_White")
    else:
        b.slab("shaft", x, y, base, width, depth, shaft_h, radius, wall)
        b.windows(name, x, y, width, depth, shaft_h, base_z=base, floors=floors, glass=glass, frame="Warm_White")
        if residential:
            for floor in range(1, floors):
                z = base + floor * step
                for side in (-1, 1):
                    px = x + side * width * (0.095 if floor % 4 < 2 else -0.095)
                    py = y + side * (depth / 2 - 0.12)
                    b.slab("loggia", px, py, z, width * 0.74, 9, 0.98, 4.4, "Warm_White")
                    b.slab("railing", px, py, z + 0.98, width * 0.72, 8.6, 2.1, 4.2, "Glass_Cyan")
                    if floor % 2:
                        b.slab(
                            "balcony-garden",
                            px + side * width * 0.18,
                            py + side * 3,
                            z + 3,
                            8,
                            2.4,
                            1.4,
                            1.1,
                            "Hedge",
                            layer="near",
                        )
        else:
            b.rotunda(x + width * 0.33, y - depth * 0.33, 8, shaft_h, cap, z=base, floors=floors)
    if sign:
        b.sign(name + "-logo", sign, x, y - depth / 2 - 1.6, height - 6.5, width * 0.74, 5.8, cap)
    if name != "headquarters":
        b.porte_cochere(x, y - depth * 0.65, width * 0.53, podium_h * 0.61, cap)
    if glazed:
        b.slab("roofline", x, y, height - 1, width + 2, depth + 2, 1.5, radius, cap)

    # The coping follows the curvature of the shaft.
    roof_z = height + 0.5
    b.parapet(
        name,
        x,
        y,
        width + 0.5,
        depth + 0.5,
        roof_z,
        trim,
        deck="Roof_Deck_Green" if crown == "garden" else "Roof_Deck",
        radius=radius,
    )
    top = roof_z + 1.29
    if crown == "spire":
        b.box(name + "-penthouse", (width * 0.56, depth * 0.56, 7.5), (x, y, top + 3.75), wall if not glazed else "Glass_Cyan", bevel=0.4)
        b.box(name + "-penthouse-cap", (width * 0.60, depth * 0.60, 0.8), (x, y, top + 7.7), cap, bevel=0.15)
        b.box(name + "-lantern", (width * 0.28, depth * 0.28, 5.5), (x, y, top + 10.6), "Glass_Glint", bevel=0.3)
        b.hip(name + "-lantern-roof", x, y, width * 0.34, depth * 0.34, top + 13.3, 5.0, cap)
        b.antenna(name + "-spire", x, y, top + 17.5, 20)
        b.rooftop(name + "-hvac", x - width * 0.34, y + depth * 0.34, top + 1.0, scale=1.1)
    elif crown == "helipad":
        b.helipad(name + "-helipad", x - width * 0.10, y - depth * 0.08, top, min(width, depth) * 0.28)
        b.box(name + "-mechanical-room", (width * 0.24, depth * 0.26, 5.2),
              (x + width * 0.33, y + depth * 0.30, top + 2.6), "Concrete_Mid", bevel=0.28)
        b.antenna(name + "-mast", x + width * 0.33, y + depth * 0.30, top + 5.2, 15)
    elif crown == "garden":
        b.box(name + "-lawn", (width * 0.62, depth * 0.52, 0.5), (x - width * 0.10, y - depth * 0.10, top + 0.25), "Lawn", bevel=0.2)
        for i, (dx, dy) in enumerate(((-0.30, -0.22), (0.02, -0.26), (-0.22, 0.10))):
            b.roof_tree(name + f"-tree-{i}", x + width * dx, y + depth * dy, top + 0.4, 1.0)
        # Timber pergola over the lounge corner.
        for dx in (-1, 1):
            for dy in (-1, 1):
                b.box(name + "-pergola-post", (0.5, 0.5, 4.2),
                      (x + width * 0.28 + dx * width * 0.10, y + depth * 0.26 + dy * depth * 0.10, top + 2.1), "Wood", layer="near")
        for i in range(5):
            b.box(name + "-pergola-beam", (width * 0.26, 0.45, 0.45),
                  (x + width * 0.28, y + depth * 0.26 + (i - 2) * depth * 0.05, top + 4.4), "Wood", layer="near")
        b.water_tank(name + "-tank", x + width * 0.30, y - depth * 0.28, top, scale=1.1)
    elif crown == "slope":
        # A raked glass crown, lit from behind, over a recessed plant floor.
        b.box(name + "-plant-floor", (width * 0.9, depth * 0.9, 3.0), (x, y, top + 1.5), "Concrete_Dark", bevel=0.2)
        b.wedge(name + "-crown-glass", x, y, width + 0.6, depth + 0.6, top + 3.0, 15.0, "Glass_Cyan", high=1)
        b.box(name + "-crown-edge", (width + 1.0, 1.0, 1.0), (x, y + depth / 2, top + 18.0), cap, bevel=0.2)
        for dx in (-1, 0, 1):
            angle = math.atan2(15.0, depth + 0.6)
            b.box(name + "-crown-rib", (0.7, math.hypot(15.0, depth + 0.6), 0.6),
                  (x + dx * (width / 2 - 0.2), y, top + 10.7), trim if dx else cap,
                  rotation=(angle, 0, 0), layer="near")
        b.antenna(name + "-mast", x + width * 0.3, y + depth * 0.42, top + 17.5, 12)
    else:  # "sign"
        b.billboard(name + "-roof-sign", sign or "SUIHAMA", x, y - depth * 0.36, top, width * 0.80, 6.5, cap)
        b.water_tank(name + "-tank", x - width * 0.26, y + depth * 0.22, top, scale=1.2)
        b.box(name + "-mechanical-room", (width * 0.30, depth * 0.28, 4.8),
              (x + width * 0.22, y + depth * 0.20, top + 2.4), "Concrete_Mid", bevel=0.28)
        b.rooftop(name + "-hvac", x + width * 0.22, y - depth * 0.08, top + 1.0, scale=1.25)


def build_downtown(spec: AssetSpec) -> Builder:
    b = Builder(spec)
    b.lot("Concrete_Light", accent="Charcoal")
    if spec.variant == 3:
        for x in (-29, -10, 10, 29):
            for y in (-20, 4, 28):
                b.cylinder("pillar", 1.2, 49, (x, y, 25), "Concrete_Mid", vertices=8)
        for floor in range(7):
            z = floor * 8 + 0.5
            b.slab("deck", 0, 4, z, 69, 59, 1.45, 10, "Concrete_Mid")
            b.slab("rail", 0, 4, z + 1.45, 70, 60, 1.4, 10, "Safety_Yellow" if floor % 3 == 0 else "Warm_White")
            b.slab("asphalt", 0, 4, z + 2.85, 67, 57, 0.25, 9, "Asphalt")
        b.rotunda(22, -15, 12, 57, "Brand_Blue", floors=7)
        for i in range(6):
            dealer.make_car(b.collection, b.root, "rooftop-car", (-25 + i * 10, 17, 51.6), dealer.CAR_COLORS[i], scale=1.65)
        for x in range(-30, 31, 10):
            b.box("bay-line", (0.42, 12, 0.09), (x, 17, 51.645), "Warm_White")
        b.box("lane", (30, 1, 0.1), (-7, -6, 51.65), "Safety_Yellow")
        for side in (-1, 1):
            b.box("arrow", (8, 1.1, 0.12), (5, -6 + 2.5 * side, 51.65), "Safety_Yellow", rotation=(0, 0, -side * 0.68))
        b.sign("parking", "P", 22, -27.4, 46, 14, 14, "Brand_Blue")
        b.porte_cochere(-12, -26, 18, 7, "Safety_Yellow")
        return b

    if spec.cells_w == 4:
        configs = {
            0: ("mixed", 0, 7, 43, 41, 112, "Facade_Brick", "Glass_Gold", "Roof_Copper", "garden", "HOTEL"),
            1: ("office", 0, 8, 44, 42, 145, "Brand_Blue_Dark", "Glass_Cyan", "Metal", "helipad", "SUIHAMA BANK"),
            2: ("apartment", -4, 8, 48, 44, 128, "Facade_Sand", "Glass_Dark", "Roof_Copper", "garden", None),
            4: ("corner", 9, 6, 45, 43, 154, "Facade_Teal", "Glass_Cyan", "Brand_Orange", "spire", "CITY TOWER"),
        }
        name, x, y, w, d, h, wall, glass, cap, crown, sign = configs[spec.variant]
        tower(b, name, x, y, w, d, h, wall=wall, glass=glass, cap=cap, crown=crown, sign=sign)
        b.mass(f"{name}-streetwing", -23, -4, 24, 55, 38, wall="Facade_White", glass=glass, floors=5, cap=cap)
        b.rotunda(-22, -26, 9.2, 26, cap, floors=3)
        b.border(27, 30, 12, 4, tall=True)
        for tx in (6, 32):
            b.tree(f"{name}-street-tree-{tx}", tx, -35.5, 1.05)
        b.planter(f"{name}-street-planter", 19, -35.5, 12, 2.6)
    elif spec.variant == 5:
        tower(b, "plaza-main", -43, 8, 47, 42, 172, wall="Brand_Blue_Dark", glass="Glass_Cyan", cap="Metal", crown="slope", sign="SUIHAMA")
        tower(b, "plaza-side", 43, 12, 43, 39, 118, wall="Facade_White", glass="Glass_Dark", cap="Brand_Orange", crown="sign", sign="PLAZA")
        b.slab("pool", 0, -22, 0.5, 32, 20, 0.5, 9.9, "Pool_Tile")
        b.lathe("fountain", 0, -22, 1, [(4, 0), (1, 6), (5, 8)], "Stone_Trim")
        b.tree("plaza-tree-a", -23, -25, 1.25)
        b.tree("plaza-tree-b", 23, -25, 1.25)
    elif spec.variant == 6:
        tower(b, "twin-west", -45, 8, 46, 42, 186, wall="Brand_Blue_Dark", glass="Glass_Cyan", cap="Metal", crown="spire")
        tower(b, "twin-east", 45, 8, 46, 42, 174, wall="Facade_Teal", glass="Glass_Cyan", cap="Brand_Orange", crown="helipad", sign="TWIN CITY")
        b.mass("twin-link", 0, 10, 50, 45, 36, wall="Facade_White", glass="Glass_Gold", floors=5, cap="Brand_Orange")
        b.rotunda(0, -9, 15, 32, "Brand_Orange", floors=3)
        b.porte_cochere(0, -24, 18, 11, "Brand_Orange")
        b.slab("skybridge", 0, 8, 85, 56, 14, 9, 6, "Glass_Dark")
        for z in (84, 94):
            b.slab("bridge-rim", 0, 8, z, 57, 15, 1.2, 6, "Warm_White")
    else:
        tower(b, "residential-main", -35, 8, 48, 42, 158, wall="Facade_Sand", glass="Glass_Dark", cap="Roof_Copper", crown="garden")
        tower(b, "residential-side", 43, 10, 42, 38, 126, wall="Facade_Brick", glass="Glass_Gold", cap="Roof_Copper", crown="sign", sign="RESIDENCE")
        for x in (-71, 0, 74):
            b.border(x, -26, 15, 6, tall=True)
            b.tree("street-tree", x, 5, 2.8)
    return b


def build_highway(spec: AssetSpec) -> Builder:
    b = Builder(spec)
    b.lot("Asphalt", accent="Safety_Yellow")
    if spec.variant == 0:
        b.mass("logistics-hall", 0, 10, 70, 52, 36, wall="Industrial_Blue", glass="Glass_Dark", floors=4, cap="Brand_Orange")
        b.gable("logistics-roof", 0, 10, 73, 55, 37, 8, "Roof_Blue")
        add_loading_doors(b, "logistics", 4, -16.4, 12, 9)
        for x in (-24, -8, 24):
            b.truck(x, -28, "Brand_Orange")
        b.barrel("dispatch-shade", 0, -17, 65, 10, 13, 3.6, "Brand_Orange")
        b.parcel(7, -29, 0.5, 8)
    elif spec.variant == 1:
        b.mass("bigbox", 0, 8, 72, 58, 40, wall="Facade_Teal", glass="Glass_Cyan", floors=5, cap="Brand_Orange")
        b.barrel("bigbox-vault", 0, 8, 73, 59, 41.4, 10, "Roof_Copper", along="x")
        b.sign("bigbox-sign", "HOME CENTER", 0, -21.9, 31, 44, 5.5, "Brand_Orange")
        b.porte_cochere(0, -21, 24, 12, "Brand_Orange")
        b.slab("lumber", 0, 8, 50.5, 18, 16, 10, 2, "Facade_Sand")
        b.box("cabin-door", (5, 0.5, 7), (0, 0, 54.5), "Wood")
        b.gable("lodge", 0, 8, 21, 19, 60.5, 8, "Brand_Orange")
        b.garage_door("store-dock", -24, -21.4, 11, 11, "Brand_Orange")
        b.parking_row("bigbox-cars", 6, -30, 56, start=0, scale=1.48)
    else:
        b.mass("motel-west", -24, 8, 24, 55, 53, wall="Facade_Sand", glass="Glass_Dark", floors=7, cap="Awning_Red")
        b.mass("motel-east", 24, 8, 24, 55, 53, wall="Facade_Sand", glass="Glass_Dark", floors=7, cap="Awning_Red")
        b.mass("motel-back", 0, 26, 28, 20, 53, wall="Facade_Brick", glass="Glass_Gold", floors=7, cap="Awning_Red")
        for floor in range(6):
            b.box(f"motel-walkway-{floor}", (70, 4.2, 0.55), (0, -18.0, 8 + floor * 7), "Concrete_Light", bevel=0.10, layer="near")
        b.parking_row("motel-cars", 5, -30, 50, start=2, scale=1.45)
        b.box("motel-sign-post", (3.0, 2.0, 25), (34, -24, 13), "Purple", bevel=0.22)
        b.sign("motel", "INN", 33, -25.3, 22, 12, 7, "Awning_Red")
        b.rotunda(0, -10, 10, 46, "Awning_Red", floors=6)
        b.porte_cochere(0, -20, 15, 9, "Awning_Red")
        b.dome("lobby-dome", 0, -10, 48.4, 10, "Roof_Red", squash=0.7)
        b.billboard("motel-roof-sign", "HOTEL", 0, 20, 55, 22, 6, "Awning_Red")
    return b


def build_parking(spec: AssetSpec) -> Builder:
    b = Builder(spec)
    b.lot("Asphalt", accent="Parking_White")
    ys = (-26, -9, 9, 26)
    for row, y in enumerate(ys):
        b.parking_row(f"surface-row-{row}", 7, y, 58, start=row * 2, rotation=math.radians(90) if row % 2 == 0 else -math.radians(90), scale=1.42)
    b.cylinder("parking-post", 0.75, 9, (33, -34, 5), "Metal")
    b.sign("parking", "P", 33, -34, 9, 9, 7, "Brand_Blue")
    for lx, ly in ((-37, 17), (37, 17), (-37, -17), (37, -17)):
        b.lamp_post(f"parking-lamp-{lx}-{ly}", lx, ly, 12, arm=1 if lx < 0 else -1)
    b.box("ticket-booth", (5, 4, 5.5), (-34, -36, 3.3), "Warm_White", bevel=0.2)
    b.box("ticket-booth-roof", (6.2, 5.2, 0.6), (-34, -36, 6.3), "Brand_Blue", bevel=0.15)
    b.box("ticket-booth-window", (3.4, 0.15, 2.0), (-34, -38.05, 4.0), "Glass_Cyan", layer="near")
    b.box("ticket-gate-arm", (10, 0.4, 0.4), (-26, -36, 3.2), "Beacon_Red", layer="props")
    return b


def build_workshop(b, *, body_shop=False):
    accent = "Brand_Orange" if body_shop else "Brand_Blue"
    b.lot("Asphalt", accent=accent)
    # Separate bays give the paint booth and service lift different clearances.
    for side in (-1, 1):
        x = side * 8.2
        y = 8 if side < 0 else 11
        h = 14 if side < 0 else 17
        b.mass("service-hall", x, y, 16.5, 30, h, wall="Facade_White", cap=accent, windowed=False)
        b.barrel("service-vault", x, y, 17.35, 30.8, h + 1.4, 4.6, "Roof_Blue", along="y")
        if side < 0:
            b.garage_door("booth", x, y - 15.4, 11.9, 10, accent)
        else:
            b.slab("lift-apron", x, -8.6, 0.52, 13, 10, 0.26, 1.3, "Concrete_Mid")
            b.box("recess", (12, 1, 11.5), (x, -4.42, 6.3), "Brand_Blue_Dark")
            for dx in (-5.45, 5.45):
                b.box("lift-column", (1, 1.35, 10), (x + dx, -6.3, 5.6), "Safety_Yellow", bevel=0.18)
            b.box("lift", (11, 5.4, 0.74), (x, -6.8, 3.5), "Metal")
            dealer.make_car(
                b.collection,
                b.root,
                "lift-car",
                (x, -6.8, 3.88),
                dealer.MATERIALS["Car_Red" if body_shop else "Car_White"],
                rotation_z=0,
                scale=1.7,
            )
            b.sign("sign", "PAINT" if body_shop else "SERVICE", x, -4.8, 14.45, 14.6, 3.25, accent)
    if body_shop:
        b.cylinder("paint-tin", 5, 8, (-8, 4, 23.5), "Brand_Orange")
        for z in (19.8, 27.5):
            b.cylinder("rim", 5.4, 0.9, (-8, 4, z), "Warm_White")
        b.cylinder("paint", 4.7, 0.4, (-8, 4, 28), "Beacon_Red")
        for x, length in ((-10, 3), (-8, 5), (-6, 2)):
            b.cylinder("drip", 0.74, length, (x, -0.86, 28 - length / 2), "Beacon_Red", vertices=10)
            b.dome("tip", x, -0.86, 28 - length, 0.74, "Beacon_Red", squash=1.3)
        b.hoop("handle", -8, 4, 25, 5.5, 0.38, "Metal", arc=math.pi)
    else:
        b.tire_sign(-8, 3, 19.6, 6.9)
        b.tyre_stack("tyres", -15, -11)
        b.tyre_stack("tyres", -11.8, -11, 3)
    b.walkway(-8)
    b.forecourt(-21, (-7, 7), start=2 if body_shop else 0)
    b.border(0, 27.4, 28, 3)
    b.border(17, -18, 3, 14, tall=True)


def build_player(spec: AssetSpec) -> Builder:
    if spec.variant in (0, 1, 2):
        return build_dealer_asset(spec)
    b = Builder(spec)
    if spec.variant == 3:
        b.lot("Asphalt", accent="Brand_Blue")
        for row, y in enumerate((-12, 0, 12)):
            b.parking_row(f"display-row-{row}", 4, y, 28, start=row * 2, scale=1.33)
        b.slab("display-shade", 0, 11, 9, 36, 12, 1.4, 4, "Brand_Blue")
        for x in (-17, 17):
            b.cylinder("shade-post", 0.55, 9, (x, 11, 5), "Stone_Trim")
        b.show_car(0, 11, 10.4, 2.38)
        b.nobori_row("display-nobori", -19.0, -17, 8, 5)
        b.lamp_post("display-lamp-a", -17.5, 17.5, 13)
        b.lamp_post("display-lamp-b", 17.5, 17.5, 13, arm=-1)
    elif spec.variant in (4, 5):
        build_workshop(b, body_shop=spec.variant == 5)
    elif spec.variant == 6:
        b.lot("Asphalt", accent="Brand_Blue")
        for side in (-1, 1):
            x = side * 7
            b.slab("wash-wall", x, 3, 0.5, 3, 25, 12, 1.45, "Brand_Blue")
            b.slab("wash-glass", x, 3, 3.5, 3.24, 19, 6.6, 1.6, "Glass_Cyan")
            for y in (-8.4, 0, 7, 14):
                b.slab("arch-foot", x, y, 0.5, 4, 1.4, 12.5, 0.6, "Warm_White")
                for i in range(7):
                    b.cylinder(
                        "roller",
                        1.68,
                        1.17,
                        (side * 4.45, y, 1.8 + i * 1.15),
                        "Glass_Glint" if i % 2 else "Roof_Blue",
                        vertices=12,
                    )
            b.border(side * 7, -14, 3, 6)
        b.barrel("tunnel", 0, 3, 18, 26, 12, 5.2, "Roof_Blue", along="y")
        b.sign("wash-sign", "WASH", 0, -10.2, 12.8, 14, 3.6, "Brand_Blue")
        for x, y, z, r in ((-3, -3, 18, 2.65), (1, -2, 20, 3.8), (4, 3, 17.8, 1.9), (-3, 7, 18.3, 2.1)):
            b.dome("foam", x, y, z, r, "Glass_Glint", squash=1)
            b.dome("highlight", x - r * 0.28, y - r * 0.7, z + r * 0.56, r * 0.28, "Warm_White", squash=1)
        b.car("wash-car", 0, -14, 1, scale=1.55)
    elif spec.variant == 7:
        b.lot("Asphalt", accent="Brand_Blue")
        for row, y in enumerate((-20, -7, 7, 20)):
            if row == 3:
                for i in range(4):
                    b.car("yard", -23 + i * 9, y, i)
            else:
                b.parking_row(f"yard-row-{row}", 6, y, 46, start=row, scale=1.38)
        b.mass("yard-office", 20, 20, 14, 14, 15, wall="Facade_White", glass="Glass_Cyan", floors=3, cap="Brand_Blue")
        b.slab("yard-awning", -8, 19, 8, 36, 14, 1, 3, "Brand_Blue")
        for x in (-25, 9):
            b.cylinder("shade-post", 0.6, 8, (x, 22, 4.5), "Stone_Trim")
        b.nobori_row("yard-nobori", -28.8, -26, 22, 6)
        for lx, ly in ((-27, 27), (-27, -1), (27, -1)):
            b.lamp_post(f"yard-lamp-{lx}-{ly}", lx, ly, 12, arm=1 if lx < 0 else -1)
    elif spec.variant == 8:
        b.lot("Concrete_Light", accent="Brand_Blue")
        b.slab("office", 0, 1.3, 0.5, 16, 14, 23, 5, "Glass_Cyan")
        for floor in range(4):
            b.slab("spandrel", 0, 1.3, 0.5 + floor * 7.4, 17, 15, 1.6, 5, "Brand_Blue")
        for x in (-4, 4):
            b.slab("office-pier", x, 1.3, 0.55, 1.2, 15, 23, 0.55, "Warm_White")
        b.porte_cochere(0, -4, 9, 5.3, "Brand_Orange")
        b.slab("office-roof", 0, 1.3, 24.3, 15.6, 13.6, 0.5, 4.5, "Roof_Deck")
        b.antenna("office-mast", 3.5, 3.5, 24.8, 9)
        b.rooftop("vent", -2, 2, 25.7)
    elif spec.variant == 9:
        b.lot("Asphalt", accent="Brand_Blue")
        b.mass("parts-hall", 0, 3, 36, 29, 27, wall="Industrial_Blue", glass="Glass_Dark", floors=3, cap="Brand_Orange", windowed=False)
        add_loading_doors(b, "parts", 2, -11.7, 11, 9)
        b.parcel(-6, 2, 29.75, 11)
        b.parcel(1, -4, 29.75, 6)
        b.sign("stock", "PARTS", 0, -12.4, 19, 24, 6, "Brand_Blue")
        b.mass("parts-office", 10, 11, 12, 12, 32, wall="Facade_White", glass="Glass_Cyan", floors=4, cap="Brand_Blue")
    elif spec.variant == 10:
        b.lot("Asphalt", accent="Brand_Blue")
        b.mass("auction-hall", 0, 9, 70, 54, 38, wall="Facade_White", glass="Glass_Cyan", floors=5, cap="Brand_Blue")
        b.barrel("auction-vault", 0, 9, 72, 56, 39.45, 13, "Roof_Blue", along="x")
        b.sign("auction-sign", "AUTO AUCTION", 0, -18.9, 31, 46, 5, "Brand_Orange")
        for fx in (-30, 30):
            b.box("auction-flagpole", (0.5, 0.5, 26), (fx, -22, 13.5), "Metal")
            b.box("auction-flag", (6, 0.2, 3.6), (fx + 3.2, -22, 24.4), "Brand_Orange" if fx < 0 else "Brand_Blue", layer="near")
        b.porte_cochere(0, -18.2, 24, 12, "Brand_Orange")
        b.cylinder("sound-block", 10, 2, (0, 9, 53.3), "Wood")
        b.cylinder("mallet", 4.5, 15, (0, 9, 58.9), "Wood", rotation=(0, math.pi / 2, 0))
        for x in (-5, 5):
            b.cylinder("brass", 4.76, 1.6, (x, 9, 58.9), "Safety_Yellow", rotation=(0, math.pi / 2, 0))
        b.cylinder("handle", 1.45, 20, (0, -0.2, 62.6), "Wood", rotation=(1.18, 0, 0))
        b.parking_row("auction-cars", 6, -30, 56, start=0, scale=1.50)
    elif spec.variant == 11:
        b.lot("Asphalt", accent="Brand_Blue")
        b.mass("player-logistics", 0, 9, 72, 52, 38, wall="Industrial_Blue", glass="Glass_Dark", floors=4, cap="Brand_Orange")
        b.gable("player-logistics-roof", 0, 9, 75, 55, 39, 10, "Roof_Blue")
        add_loading_doors(b, "player-logistics", 4, -17.2, 12, 10)
        for x in (-24, -8, 24):
            b.truck(x, -29, "Brand_Blue")
        b.parcel(8, -28, 0.5, 6)
        b.parcel(12, -32, 0.5, 4)
    else:
        b.lot("Concrete_Light", accent="Brand_Blue")
        tower(b, "headquarters", 0, 4, 37, 35, 128, wall="Brand_Blue_Dark", glass="Glass_Cyan", cap="Brand_Orange", crown="helipad", sign="AUTO CITY")
        b.mass("hq-podium", 0, 6, 54, 43, 30, wall="Facade_White", glass="Glass_Cyan", floors=4, cap="Brand_Blue")
        b.rotunda(0, -13, 10, 22, "Brand_Blue", floors=2)
        b.show_car(0, -17.6, 24.4, 2.3)
        b.porte_cochere(0, -22.7, 13, 8, "Brand_Orange")
        for x in (-19, 19):
            b.border(x, -22, 13, 5, tall=True)
    return b


def build_asset(spec: AssetSpec) -> Builder:
    if spec.category == "generalResidential":
        return build_residential(spec)
    if spec.category == "luxuryResidential":
        return build_luxury(spec)
    if spec.category == "commercial":
        return build_commercial(spec)
    if spec.category == "industrial":
        return build_industrial(spec)
    if spec.category == "downtown":
        return build_downtown(spec)
    if spec.category == "highway":
        return build_highway(spec)
    if spec.category == "parking":
        return build_parking(spec)
    return build_player(spec)


def convert_and_merge(builder: Builder) -> dict[str, int | float]:
    """Bake modifiers and merge meshes by (LOD layer, material)."""
    collection = builder.collection
    scene = bpy.context.scene
    if collection.name not in scene.collection.children:
        scene.collection.children.link(collection)
    bpy.context.view_layer.update()

    # Read evaluated geometry directly instead of invoking an operator for
    # each tiny window/roof piece. The output is one mesh per material and LOD,
    # in world coordinates, so rotated roof seams cannot inflate export bounds.
    depsgraph = bpy.context.evaluated_depsgraph_get()
    grouped = {}
    for obj in list(collection.all_objects):
        if obj.type not in {"MESH", "CURVE", "FONT"}:
            continue
        temporary = obj.type != "MESH" or bool(obj.modifiers)
        mesh = bpy.data.meshes.new_from_object(obj.evaluated_get(depsgraph), depsgraph=depsgraph) if temporary else obj.data
        if mesh is None:
            continue
        layer = obj.get("lod_layer", "main")
        material = mesh.materials[0] if mesh.materials else dealer.MATERIALS["Concrete_Light"]
        key = (layer, material.name)
        vertices, faces, smoothing = grouped.setdefault(key, ([], [], []))
        offset = len(vertices)
        matrix = obj.matrix_world
        vertices.extend(tuple(matrix @ vertex.co) for vertex in mesh.vertices)
        faces.extend(tuple(offset + i for i in polygon.vertices) for polygon in mesh.polygons)
        smoothing.extend(polygon.use_smooth for polygon in mesh.polygons)
        if temporary:
            bpy.data.meshes.remove(mesh)

    for obj in list(collection.all_objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    root = dealer.empty(f"ROOT_{builder.spec.asset_id}", collection)
    root["city_asset_id"] = builder.spec.asset_id
    near = dealer.empty("near-details", collection)
    props = dealer.empty("prop-details", collection)
    near.parent = root
    props.parent = root
    joined_count = 0
    polygon_count = 0
    for (layer, material_name), (vertices, faces, smoothing) in sorted(grouped.items()):
        mesh = bpy.data.meshes.new(f"{layer}-{material_name}")
        mesh.from_pydata(vertices, [], faces)
        mesh.materials.append(dealer.MATERIALS[material_name])
        for polygon, smooth in zip(mesh.polygons, smoothing):
            polygon.use_smooth = smooth
        mesh.update()
        node = bpy.data.objects.new(f"{layer}-{material_name}", mesh)
        collection.objects.link(node)
        node.parent = near if layer == "near" else props if layer == "props" else root
        node["lod_layer"] = layer
        joined_count += 1
        polygon_count += len(faces)

    bpy.context.view_layer.update()
    bounds = []
    for obj in collection.all_objects:
        if obj.type != "MESH":
            continue
        bounds.extend(obj.matrix_world @ Vector(corner) for corner in obj.bound_box)
    min_z = min(point.z for point in bounds)
    max_z = max(point.z for point in bounds)
    min_x = min(point.x for point in bounds)
    max_x = max(point.x for point in bounds)
    min_y = min(point.y for point in bounds)
    max_y = max(point.y for point in bounds)
    if min_z < -0.0001:
        raise RuntimeError(f"{builder.spec.asset_id} extends below ground: {min_z}; " + str([(o.name, min((o.matrix_world @ Vector(v)).z for v in o.bound_box)) for o in collection.all_objects if o.type == "MESH" and min((o.matrix_world @ Vector(v)).z for v in o.bound_box) < -0.001]))
    if min_x < -builder.width / 2 - 0.001 or max_x > builder.width / 2 + 0.001:
        raise RuntimeError(f"{builder.spec.asset_id} exceeds footprint width: {min_x}...{max_x}")
    if min_y < -builder.depth / 2 - 0.001 or max_y > builder.depth / 2 + 0.001:
        raise RuntimeError(f"{builder.spec.asset_id} exceeds footprint depth: {min_y}...{max_y}")

    if joined_count > 64:
        raise RuntimeError(f"{builder.spec.asset_id} exceeds the draw budget ({joined_count})")
    return {
        "geometry_nodes": joined_count,
        "polygons": polygon_count,
        "minimum_height": round(min_z, 4),
        "maximum_height": round(max_z, 4),
    }


def export_usdz(builder: Builder) -> Path:
    scene = bpy.data.scenes.new(f"Export_{builder.spec.asset_id}")
    scene.collection.children.link(builder.collection)
    bpy.context.window.scene = scene
    bpy.ops.object.select_all(action="DESELECT")
    for obj in builder.collection.all_objects:
        obj.select_set(True)
    root = next((obj for obj in builder.collection.objects if obj.name.startswith("ROOT_")), None)
    if root:
        bpy.context.view_layer.objects.active = root

    path = RUNTIME_DIR / f"{builder.spec.asset_id}.usdz"
    bpy.ops.wm.usd_export(
        filepath=str(path),
        selected_objects_only=True,
        export_animation=False,
        export_materials=True,
        export_normals=True,
        export_uvmaps=True,
        export_custom_properties=True,
        use_instancing=True,
        triangulate_meshes=True,
        generate_preview_surface=True,
        export_lights=False,
        export_cameras=False,
        convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z",
        export_global_up_selection="Y",
        convert_scene_units="METERS",
        meters_per_unit=1.0,
    )
    bpy.ops.object.select_all(action="DESELECT")
    return path


def make_preview_scene(
    name: str,
    builders: list[Builder],
    *,
    columns: int,
) -> bpy.types.Scene:
    # Lay out in camera space. Fit each model including its roof to its cell.
    scene = bpy.data.scenes.new(f"Preview_{name}")
    preview_collection = bpy.data.collections.new(f"Preview_{name}_Instances")
    scene.collection.children.link(preview_collection)
    rows = math.ceil(len(builders) / columns)
    cell = 140
    for index, builder in enumerate(builders):
        column, row = index % columns, index // columns
        n = min(columns, len(builders) - row * columns)
        corners = [
            obj.matrix_world @ Vector(point)
            for obj in builder.collection.all_objects
            if obj.type == "MESH"
            for point in obj.bound_box
        ]
        heights = [(v.y - v.x + 2 * v.z) / math.sqrt(6) for v in corners]
        scale = cell * 0.88 / max((builder.width + builder.depth) / math.sqrt(2), max(heights) - min(heights))
        horizontal = (column - (n - 1) / 2) * cell
        vertical = ((rows - 1) / 2 - row) * cell - (max(heights) + min(heights)) / 2 * scale
        instance = bpy.data.objects.new(f"Preview_{builder.spec.asset_id}", None)
        instance.instance_type = "COLLECTION"
        instance.instance_collection = builder.collection
        instance.scale = (scale,) * 3
        instance.location = (
            (horizontal - vertical * math.sqrt(3)) / math.sqrt(2),
            (horizontal + vertical * math.sqrt(3)) / math.sqrt(2),
            0,
        )
        preview_collection.objects.link(instance)

    rig = dealer.configure_render(scene, columns * 540, rows * 540)
    scene.view_settings.exposure = -0.18
    scene.view_settings.view_transform = "Standard"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 8
    scene.cycles.max_bounces = 2
    scene.cycles.use_denoising = True
    dealer.add_render_rig(
        scene,
        rig,
        camera_location=(760, -760, 760),
        target=(0, 0, 0),
        ortho_scale=cell * max(columns, rows),
        backdrop_size=(2400, 2400),
    )
    scene.camera.data.clip_end = 3000
    # Keep tall silhouettes from throwing shadows into neighbouring cells.
    sun = next(obj for obj in rig.objects if obj.type == "LIGHT" and obj.data.type == "SUN")
    sun.location = (-65, -82, 240 if name == "downtown" else 165)
    sun.data.color = (1.0, 0.93, 0.82)
    dealer.look_at(sun, (0, 0, 0))
    scene.render.filepath = str(PREVIEW_DIR / f"{name}.png")
    return scene


def main() -> None:
    SOURCE_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    RUNTIME_DIR.mkdir(parents=True, exist_ok=True)

    dealer.reset_file()
    dealer.build_materials()
    add_library_materials()
    bpy.context.scene.name = "Library_Work"

    builders: list[Builder] = []
    manifest_entries = []
    for index, spec in enumerate(ASSETS, start=1):
        print(f"[{index:02d}/{len(ASSETS)}] Building {spec.asset_id}", flush=True)
        bpy.context.window.scene = bpy.data.scenes["Library_Work"]
        builder = build_asset(spec)
        metrics = convert_and_merge(builder)
        export_path = export_usdz(builder)
        # Each export scene keeps its asset alive. Remove finished collections
        # from the work scene so later builders do not reevaluate the whole city.
        bpy.data.scenes["Library_Work"].collection.children.unlink(builder.collection)
        manifest_entries.append({
            **asdict(spec),
            "width": spec.width,
            "depth": spec.depth,
            "runtime_path": str(export_path.relative_to(PROJECT_DIR)),
            **metrics,
        })
        builders.append(builder)

    categories = {
        "residential": [b for b in builders if b.spec.category in {"generalResidential", "luxuryResidential"}],
        "commercial": [b for b in builders if b.spec.category in {"commercial", "highway", "parking"}],
        "industrial": [b for b in builders if b.spec.category == "industrial"],
        "downtown": [b for b in builders if b.spec.category == "downtown"],
        "player_facilities": [b for b in builders if b.spec.category == "playerFacility"],
    }
    preview_scenes = [
        make_preview_scene(name, group, columns=3 if len(group) <= 9 else 4) for name, group in categories.items()
    ]
    for scene in preview_scenes:
        bpy.context.window.scene = scene
        print(f"Rendering {scene.render.filepath}", flush=True)
        bpy.ops.render.render(write_still=True)

    manifest = {
        "schema": 1,
        "cell_size": 20,
        "front_edge_blender": "negative_y",
        "front_edge_scenekit": "positive_z",
        "asset_count": len(manifest_entries),
        "assets": manifest_entries,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")

    bpy.context.window.scene = preview_scenes[-1]
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), compress=True)
    print(f"Saved {BLEND_PATH}")


if __name__ == "__main__":
    main()
