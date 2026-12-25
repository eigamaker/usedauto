"""Bake short-range, direction-independent occlusion for the SceneKit lot surfaces.

Run after build_city_asset_library.py with Blender in background mode.
"""

import math
from pathlib import Path
import struct
import sys
import zlib

import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_city_asset_library import ASSETS, BLEND_PATH, RUNTIME_DIR

OUTPUT = RUNTIME_DIR.parent / "LotShadows"
# Above parking lines and pavement, below the plinths and car bodies.
SURFACE = 0.78


def chunk(kind, data):
    return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))


def write_mask(path, rows):
    """Grayscale + alpha, with a transparent background and linear opacity."""
    header = struct.pack(">IIBBBBB", len(rows[0]) // 2, len(rows), 8, 4, 0, 0, 0)
    payload = b"".join(b"\x00" + row for row in rows)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
                     + chunk(b"IDAT", zlib.compress(payload, 9)) + chunk(b"IEND", b""))


def bake(spec):
    vertices, faces = [], []
    for obj in bpy.data.collections["Asset_" + spec.asset_id].all_objects:
        if obj.type != "MESH":
            continue
        first = len(vertices)
        vertices.extend(obj.matrix_world @ v.co for v in obj.data.vertices)
        for polygon in obj.data.polygons:
            ids = tuple(first + i for i in polygon.vertices)
            if min(vertices[i].z for i in ids) < 7 and max(vertices[i].z for i in ids) > SURFACE:
                faces.append(ids)
    tree = BVHTree.FromPolygons(vertices, faces)
    # Cosine-weighted hemisphere. Use identical directions at all texels to
    # avoid speckle and let the GPU mipmap the small-scale contacts.
    directions = []
    for i in range(24):
        r = math.sqrt((i + 0.5) / 24)
        angle = i * 2.39996323
        directions.append(Vector((r * math.cos(angle), r * math.sin(angle), math.sqrt(1 - r*r))))
    density = min(3, 360 / max(spec.width, spec.depth))
    width, depth = round(spec.width * density), round(spec.depth * density)
    rows = []
    for j in range(depth):
        y = spec.depth * (0.5 - (j + 0.5) / depth)
        row = bytearray()
        for i in range(width):
            x = spec.width * ((i + 0.5) / width - 0.5)
            origin = Vector((x, y, SURFACE))
            occlusion = 0
            for direction in directions:
                distance = tree.ray_cast(origin, direction, 6.0)[3]
                if distance is not None:
                    occlusion += (1 - distance / 6.0) ** 2
            row.extend((22, round(184 * occlusion / len(directions))))
        rows.append(row)
    write_mask(OUTPUT / (spec.asset_id + ".png"), rows)


if __name__ == "__main__":
    bpy.ops.wm.open_mainfile(filepath=str(BLEND_PATH))
    OUTPUT.mkdir(exist_ok=True)
    for spec in ASSETS:
        print("Baking", spec.asset_id, flush=True)
        bake(spec)
