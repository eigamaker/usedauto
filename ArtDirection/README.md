# Used Car City — Visual Direction

The runtime city is a sunny, miniature coastal town, with the legible silhouettes
and tactile architecture of a casual city-building game. The map uses 46 authored
Blender assets, exported as SceneKit USDZ geometry; no building is a billboard.

![Six examples of the city architecture](city-buildings.png)

## Projection and placement

- One grid cell is `20 × 20` world units.
- The orthographic camera is fixed at `45°` azimuth and `35.26439°` elevation.
- Asset origins are at the footprint centre, on the ground.
- Pavement follows the catalog footprint with rounded corners and gaps at the
  driveways. Quarter turns preserve grid placement.
- Zoom keeps the isometric angle fixed and leaves a margin around the city at the widest step.

## Architecture

- Homes pair cross gables and round attic lights with turret windows, chimneys,
  stepping stones and planted gardens. Villas use terraces and curved pool decks.
- At street level, use a scalloped awning, a glazed bay or a sheltered entrance.
  At map scale, give each shop a recognizable object such as a cup or shopping bag.
- Player dealerships share a cobalt fascia, orange rooftop coupe and a central
  promenade. Larger sites add a glass rotunda and a covered handover bay.
- Workshop lifts, a tyre or paint tin, and the wash tunnel's rollers and foam
  distinguish the different vehicle services.
- Curved ribbon windows identify offices. Staggered planted balconies identify
  apartments. Industrial halls use sawtooth, pitched and barrel roofs, with
  truck bays, tanks, silos or cooling towers visible above the street.

## Landscape

- `CityLandscape.swift` builds the streets and the outskirts in world units.
  Street trees use branching trunks, overlapping crowns and flower beds.
  Fir trees and broadleaf trees use simpler profiles on distant slopes.
- The same travel axes that guide traffic place raised curbs, signal heads,
  streetlights, drain covers and bridge rails. The small amber squares mark
  crossing entrances. Keep the road markings visible between planters.
- The shore path follows beach cells. Palms and striped parasols sit behind
  the wet sand. The islands, cable bridge and shallow-water shader use the
  coordinates of Suihama Bay. Reposition them if the coastline changes.
- Hill slopes, wind turbines, boats and the tunnel island are scenery only.
  They have no selection metadata and occupy no playable lots.

## Rendering

- Warm directional sun, cool ambient and opposite fill preserve shaded wall colour.
- A 2048-pixel sun shadow map follows the camera focus and zoom. Screen-space
  ambient occlusion adds depth around roof courses and window reveals.
- Glazing picks up a sky gradient and stylized diagonal highlights. Fine
  surface grain on masonry fades with distance.
- Essential windows and architectural silhouettes stay in the main LOD. Fine
  reflections, lettering, equipment, vehicles and flowers have separate detail layers.
- USDZ scenes are loaded once per asset type and cloned with shared geometry.
- Street furniture and foliage use vertex colours and spatial batches so each
  leaf cluster or lamp does not require its own draw call.
- Runtime ground textures use normal alpha compositing and restrained grain so
  translucent texture detail never creates dark holes in grass or asphalt.
- Blender bakes a separate contact mask for each asset. The mask follows the
  lot rotation and scale, and is displayed with the vehicle and landscape props.
- Wide views prioritize the player, founding sites and auction house. Rival
  names return in the competition layer or at 75% zoom and closer. Labels
  yield to higher priorities when their projected rectangles overlap.

## Source and previews

`ArtSource/Blender/build_city_asset_library.py` assembles all 46 assets using
the profiles and props in `city_architecture.py` and the shared modelling
helpers in `build_used_car_dealers.py`. Rebuilding produces the `.blend`, runtime `.usdz`
files, footprint manifest, and category contact sheets. See the
[asset library README](../ArtSource/Blender/CityAssetLibrary/README.md).

[`used-car-city-visual-target.png`](used-car-city-visual-target.png) remains the
original art-direction reference. The older `runtime-*.png` screenshots predate
the current models. The overview and category sheets use Blender studio lighting.
