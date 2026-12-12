# Rebuilding the portrait

The native editor ships the baked head and texture. These offline tools require Python 3, NumPy and Pillow. No Python dependencies are needed for drawing a character in Studio.

Copy the following data files from [MakeHuman revision a8bc2d54](https://github.com/makehumancommunity/makehuman/tree/a8bc2d54ff0ac92e78ff71431b1023eda42bf482/makehuman/data) into one input directory, retaining the basenames.

* `3dobjs/base.obj`
* `targets/macrodetails/{asian,caucasian}-female-young.target`
* The seven `.target` files named by `channels` in `bake.py`, from `targets/expression/units/caucasian`

Extract `skins/young_caucasian_female2/young_lightskinned_female_diffuse2.png` from the [CC0 system assets](https://files.makehumancommunity.org/asset_packs/makehuman_system_assets/makehuman_system_assets_cc0.zip) into the same directory. See [asset credits](../../resources/LifeForge/CREDITS.md).

From the native directory run

```sh
python3 tools/life-forge/bake.py "$INPUT" resources/LifeForge/profile.azskin
python3 tools/life-forge/material.py "$INPUT/young_lightskinned_female_diffuse2.png" resources/LifeForge/complexion.png
```

## AZP1

The 24-byte little-endian header contains the magic, vertex count, index count, joint count, frame count and number of vertices with expressions. The mesh contains 16 floats per vertex (position, normal, UV and two four-component material records), 32-bit triangle indices padded to 16 bytes, and one identity palette. The animated prefix has seven pairs of four-float position and normal deltas per vertex. The channel order matches `channels`. The two eye targets use shader coordinates. Hair ribbons have a guide coordinate from follicle to tip, a strand tangent and a length scale. The simulation changes draw uniforms, leaving the baked model intact.

## Standalone example

Create one Portrait human in a fresh 3D Empty project and save it. Run the following with a new destination directory to stage a copy with a portrait camera, coat, dialogue and wind controls.

```sh
python3 tools/life-forge/preview.py "$PROJECT" build/forge/examples/Portrait
```

Open the copy and run it. Use 1 for the portrait, 2 to walk, 3 to run, Space to repeat the line and W to toggle wind.
