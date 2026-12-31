# Azora Studio

[Windows x64 development build, Vulkan and startup scripts](native/windows/README.md)

Azora Studio and Launcher must be written entirely in **azora-lang** and compiled
through **LLVM** to native executables. The installed product must have no
JAR/JVM dependency, including its bundled build tools and language services.

- **Launcher** installs and launches Studio versions side by side.
- **Studio** creates and opens projects and provides the editor workspace with docking panels, scene editing,
  project and asset tools, source intelligence, build/play and undo/redo.

## Architecture

Application code, UI, editor state and project services belong in Azora packages.
The Engine provides native rendering, window/input and platform integration.
Compiler and language services communicate through native APIs or a native
protocol endpoint. Installed tools must match the Engine/runtime/stdlib versions.

The [native architecture contract](NATIVE_ARCHITECTURE.md) records the required
implementation and acceptance gates.

## Current status

**Native Studio is in development and is not ready for installation**, but it
runs: `bash native/tools/run.sh` opens the Azora-written Studio, rendered by the
Engine and compiled through LLVM with the native compiler. It has a themed
retained workspace (toolbar, hierarchy, project, inspector, console/problems
dock, status bar), a syntax-coloured source editor with selection, clipboard and
undo, an ECS scene viewport with drag editing, live semantic diagnostics with
navigation, and build/run through the native compiler. Studio opens a project
browser at startup with recent projects, a file picker and built-in starter templates. It runs clean under
Apple ASan/UBSan.

Preserve the Kotlin/Compose prototype as behavior/UI reference for the port;
its successful builds do not qualify the native Studio.

The [foundation inventory](../azora-lang/ROADMAPs/FOUNDATION_REPAIR_2026_10_04.md)
tracks the remaining ownership, ABI and Engine compatibility repairs. Installed
distribution and complete editor language services remain acceptance gates.
Slice evidence is in [native qualification](native/NATIVE_QUALIFICATION_2026_10_06.md).

Existing prototype architecture and build instructions are documented separately
in [the legacy prototype reference](docs/LEGACY_PROTOTYPE.md).

## Landscape, roads and driving

Open `../azora-engine/templates/dolomites-drive` as a project in native Studio.
The **World** menu has the built-in
landscape, vehicle start, atmosphere and road tools. The inspector edits the
selected entity's component settings.

- Choose **World → Roads…** for streets. Pick a type, click where the street begins and where it ends: it is there with
  asphalt, curbs, sidewalks and lines, and cars drive on it. See [Drawing streets](native/README.md#drawing-streets).
- The older roads are still there. Choose **New Spline Road**, then click the terrain to lay out ordered control
  points. Choose **Select** to end placement. Adjust a point with the transform
  gizmo, and set lanes in each direction, lane width, shoulder and grading on
  the road entity. The terrain adapts to the authored road profile.
- Place a **T-Junction**, **Crossroads** or **Roundabout** before laying out its
  approaches. Points snap to the junction centre or the roundabout rim. Rotate
  T-junctions and crossroads to align their branches.
- Choose **World → Landscape…** and **New Landscape** for land up to 8 km a side.
  Raise, dig, smooth, flatten or carve a cave with a brush up to 128 m wide each
  way; roads, plants and groves can lie on it. A P2 or P5 PGM selected in Assets
  still makes an image terrain with **Create Landscape from Heightmap**.
- Choose **World → Foliage Paint…** to paint or erase grass and firs on a
  landscape. Drag in the viewport and set brush radius and density in the
  Foliage panel. Each stroke supports Undo and Redo and is saved with the scene.
- Choose **World → Decals…** to put dirt, cracks, oil, leaves or paint on
  whatever is in view. Pick a picture, look at it under the pointer, click.
  Escape puts the tool away; the decal is then moved, turned, sized and deleted
  like any other object. `Laid` is for paint and arrows on roads.
- Choose **Run App** to drive. Use WASD or the arrows, Shift for the handbrake,
  and Space to switch between car and motorcycle. Edit the vehicle's tuning on
  its start entity and the weather preset on the atmosphere entity.

## Native acceptance

A matching installed native toolchain must create, edit, build, play, save and
reopen a real Engine project, with diagnostics and source navigation. Qualification
includes dependency inspection, ownership/resource shutdown, callback behavior,
sanitizer checks and reproducible builds on each supported platform.

## License

Proprietary - DoubleGArts
