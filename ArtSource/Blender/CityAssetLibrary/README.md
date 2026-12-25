# UsedCarCity Blender Asset Library

This library contains the 46 authored city assets used by the SceneKit map.

## Files

- `used_car_city_asset_library.blend` — editable Blender source with one
  collection per `CityAssetID` and category preview scenes.
- `previews/` — rendered isometric contact sheets for visual review.
- `city_asset_manifest.json` — footprint, height, polygon, node, and runtime
  path validation results.
- `../../../UsedCarCity/Art.scnassets/CityBuildings/*.usdz` — material-merged
  runtime exports copied into the iOS app bundle.
- `../../../UsedCarCity/Art.scnassets/LotShadows/*.png` — baked lot contact
  masks for the same assets.

## Art and scale contract

- One grid cell is 20 world units.
- The origin is the footprint centre at ground level.
- Negative Y in Blender is the public/front edge. It becomes positive Z in
  SceneKit and corresponds to the catalog's south-facing default.
- Rounded paving reaches the catalog bounds along both axes. The map adds
  planting and a walkway where a player's site is smaller than the parcel.
- Buildings and vehicles intentionally use symbolic game scale. Architecture
  occupies most of its parcel and cars are oversized for isometric readability.
- Main silhouettes and window openings stay visible at every zoom. Reflections,
  letters, roof equipment and vehicle/landscape props use separate LOD layers.
- Keep the west driveway and central pedestrian path in `forecourt` and
  `walkway` aligned with the traffic in `StoreDioramaView.swift`.
- Roof sculptures, large trees and vehicles on lifts remain visible at every
  zoom. The generators in `../city_architecture.py` provide curved plans,
  turned profiles, tubular hoops, storefronts and street furniture.

## Rebuild

From the project root:

```sh
/Applications/Blender.app/Contents/MacOS/Blender \
  --background --factory-startup \
  --python ArtSource/Blender/build_city_asset_library.py

# Refresh contact masks after changing asset geometry.
/Applications/Blender.app/Contents/MacOS/Blender \
  --background --factory-startup --python-exit-code 1 \
  --python ArtSource/Blender/bake_contact_shadows.py

# Refresh the transparent title illustration from the exported dealership.
/Applications/Blender.app/Contents/MacOS/Blender \
  --background --factory-startup \
  --python ArtSource/Blender/render_title.py
```

The build evaluates modifiers directly, batches meshes by material and LOD,
and validates ground and footprint bounds before producing the `.blend`,
previews, manifest, and runtime USDZ files. Finished assets are removed from the
work scene to keep subsequent builds independent of the library's size.

The contact sheets use Blender studio lighting and frame each model separately.
Use the manifest for comparisons of footprint size and height.
