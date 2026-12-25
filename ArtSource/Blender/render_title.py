"""Render the title's transparent diorama from the same meshes as the map.

Run with Blender in background mode after building the city library.
"""

from pathlib import Path
import sys

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_city_asset_library import (
    ASSETS,
    BLEND_PATH,
    PROJECT_DIR,
    Builder,
    add_library_materials,
    dealer,
)


def main():
    dealer.reset_file()
    dealer.build_materials()
    add_library_materials()
    scene = bpy.context.scene
    name = "Asset_playerLargeDealer"
    with bpy.data.libraries.load(str(BLEND_PATH)) as (_, output):
        output.collections = [name]
    scene.collection.children.link(output.collections[0])

    # Raised island and access roads framing the showroom.
    b = Builder(next(spec for spec in ASSETS if spec.asset_id == "playerLargeDealer"))
    scene.collection.children.link(b.collection)
    b.slab("soil", 0, -6, -5.2, 105, 115, 4.4, 13, "Wood")
    b.slab("turf", 0, -6, -2.7, 106, 116, 2.6, 13, "Lawn")
    b.slab("sidewalk", 0, -1, -0.15, 86, 87, 0.15, 9, "Concrete_Warm")
    b.slab("road", 0, -51, -0.14, 105, 13, 0.2, 6, "Asphalt")
    for i in range(-5, 6):
        b.box("divider", (4, 0.55, 0.05), (i * 9, -51, 0.1), "Parking_White")
    for i, (x, index) in enumerate(((-32, 4), (-4, 2), (23, 0))):
        dealer.make_car(
            b.collection,
            b.root,
            "traffic",
            (x, -54 if i % 2 else -48, 0.12),
            dealer.CAR_COLORS[index],
            rotation_z=3.14159 if i % 2 else 0,
            scale=1.84,
        )
    for side in (-1, 1):
        b.border(side * 46, -10, 7, 46, tall=True)
        b.tree("avenue", side * 46, 21, 2.35)
        b.cypress(side * 41, 37, 5.2)
        b.cypress(side * 46, -34, 3.9)
        b.border(side * 17, -60, 31, 5)
        b.border(side * 15, 45, 32, 6, tall=True)
    for x, y, s in ((-25, 41, 3.2), (-5, 42, 2.45), (27, 42, 3.0)):
        b.tree("grove", x, y, s)
    rig = dealer.configure_render(scene, 1536, 1024)
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = -0.12
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 16
    scene.cycles.max_bounces = 3
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    dealer.add_render_rig(
        scene, rig, camera_location=(189, -268, 207), target=(0, -6, 6.8), ortho_scale=167, backdrop_size=(1, 1)
    )
    for obj in rig.objects:
        if obj.type == "MESH":
            obj.hide_render = True
        elif obj.type == "LIGHT" and obj.data.type == "SUN":
            obj.data.color = (1, 0.94, 0.83)
    scene.render.filepath = str(
        PROJECT_DIR / "UsedCarCity/Assets.xcassets/TitleDealer.imageset/TitleDealer.png"
    )
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    main()
