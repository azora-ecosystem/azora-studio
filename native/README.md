# Native Studio

Studio and Launcher are authored in Azora and compiled to native LLVM executables.
The native compiler is the existing semantic pipeline compiled with Kotlin/Native;
it needs no JVM at runtime. This remains a development build with open product
qualification gates, recorded in `NATIVE_ARCHITECTURE.md`.

See the [Life Forge, Vehicle Workshop and ChatGPT guide](FORGE.md) for editor controls, code examples and the scene enum migration.

## Run it

```sh
bash native/tools/run.sh                         # Studio Project Browser
bash native/tools/run.sh studio /abs/path/project
bash native/tools/package-studio.sh 0.1.0-dev     # add a package to the local catalog
bash native/tools/run.sh launcher                # Studio Library
```

`run.sh` selects `../azora-lang`'s release native compiler (falling back to the
debug one), the standard library and the Engine beside this checkout, builds the
window, and creates a project from the Engine's ECS template when an explicit
new project directory is supplied. Override the defaults with
`AZORA_NATIVE_COMPILER`, `AZORA_STDLIB`, `AZORA_ENGINE_HOME` or `AZORA_STUDIO_PROJECT`.

Choose **Install** in the Launcher to copy a catalog package into
`~/Library/Application Support/Azora Studio/Versions`. **Install from file…**
selects a Studio `.app` package from another folder. **Launch** opens that
version's Project Browser. **Projects** watches `~/Documents/Azora` for
projects and reads the display names from `azora.azon`. A `thumbnail.png`,
`thumbnail.jpg` or `thumbnail.jpeg` in a project's root supplies its image.
You can also open a recent project, browse for a directory or `azora.azon` file,
or create a project from a template.
The development catalog is `native/build/catalog`. Set `AZORA_STUDIO_CATALOG`
or `AZORA_STUDIO_LIBRARY` to use different directories.

Packages contain the corresponding native compiler, Engine, stdlib, runtime
and shaders for macOS on Apple silicon. Building and running projects uses the
macOS developer tools and Python 3.

## Verify the project starters

Run these commands from the Studio checkout. The tests create temporary projects
through the same creation service as New Project. The default test checks the
sources and links each executable, including the Engine packages.

```sh
bash native/tests/templates.sh
```

With the development window built, the following test runs each new project
in the Studio viewport and then as a standalone macOS app. It waits for 90 game
frames in the viewport and captures the standalone game at frame 80. Set
`AZORA_STUDIO_SHOTS` to an absolute directory to keep the screenshots.

```sh
bash native/tests/templates.sh --play
bash native/tests/racing.sh
bash native/tests/motion.sh
```

If a project fails to build, Studio opens **Console** with the compiler output.
When updating the compiler from source, rebuild it with `make BUILD=release`
in the adjacent `azora-lang` checkout before building Studio.

## Android on a connected device

In Project Browser choose **New project → 3D Racing**, click **Create** and
enter the project name. Use **Run → Build Android APK** to build without a device,
or **Android** in the toolbar (**Run → Run on Android**, ⇧⌘R) to build, install
and launch on an authorized device. With multiple devices Studio asks which
one to use. It waits for the first Vulkan presentation before reporting success.
Check **Console** for the selected Vulkan level, APK path and errors.

Install Android SDK platform-tools, a platform and build-tools, an NDK,
a JDK and glslangValidator. The SDK defaults to `~/Library/Android/sdk`.
Override it with `ANDROID_SDK_ROOT` or `ANDROID_HOME` before starting Studio.
The debug APK and its local signing key are in `.azora-build/vulkan-android/`.
Android deployment leaves desktop Run and Play in Editor unchanged.

The 3D Racing template opens in landscape on Android. Drag the left stick
horizontally to steer. Release to center it. DRIFT is above the stick and
the BRAKE and GAS pedals are on the right. Hold BRAKE at rest to reverse.
Tap CAMERA, RESET or the map. The FPS readout averages the previous half
second of frame times. Desktop controls remain available.

## Apple silicon releases

The public Launcher reads `https://azorastudio.org/downloads/macos-arm64/catalog.json` at startup, on **Refresh**, and once a minute while open. **Update** replaces the installed Studio bundle atomically when the catalog offers a higher `versionCode` for the same Studio version. Studio must be closed during the replacement. Projects stay in their own folders, with `~/Documents/Azora` as the default.

```sh
bash native/tools/package-release.sh 1 native/build/macos-test --local
```

`--local` creates a DMG and Studio archive for loopback testing. Serve the output directory on `127.0.0.1` and set `AZORA_STUDIO_CATALOG_URL` to its `catalog.json` URL when launching the test app. `--public` signs the apps and notarizes the distribution through Apple. Set `AZORA_SIGN_IDENTITY` to the Developer ID Application identity, `AZORA_SIGN_TEAM` to its Team ID, and `AZORA_NOTARY_PROFILE` to a configured Keychain profile.

To publish, attach `catalog.json`, the Launcher DMG and the Studio ZIP to the public `macos-v0.1-dev` release in `azoralabs/azora-studio`. For updates, increment `versionCode`, upload the new archives, then replace `catalog.json`. Run the `azora-studio-website` deployment to publish the verified files at `azorastudio.org`. The website displays the download after the public catalog is served.

## Project previews and materials

Set `project.editorPreviewSources` in `azora.azon` to the project-relative
`.az` modules to include in the development Studio build. Run `run.sh studio`
with that project after changing those modules. Preview systems declare
`@System(editor: true)`. Also list the other project modules they import
unless they already come from an Engine package.

**Preferences → Scene Viewport → Simulations** pauses the editor's simulation
clock and resumes from the displayed frame. Startup and render systems still
prepare and draw the scene. Update systems that synchronize authored inputs
without advancing time can also declare `editorWhilePaused: true`.

The Assets panel creates material shaders as `.az` files with an
`@Execution("GPU")` module. Saving a shader requests a Metal build and reloads
the compiled material in the viewport.

## What is in it

- `src/window.az` — the Studio window: frame loop, input, the custom-drawn source
  editor (Menlo, syntax colours, line gutter, selection, caret), scene viewport
  (grid, entity glyphs, selection gizmo, drag to move) and console.
- `src/workspace.az` — the retained Engine constructor tree: toolbar, hierarchy,
  project browser, dock tabs, inspector with steppers, console/problems dock and
  status bar, plus the Azora design tokens as modifier links.
- `src/problems.az` — reads the native compiler's `inspect` protocol into
  diagnostics with UTF-8 line/byte spans.
- `src/editor.az` — source buffers with bounded undo/redo (typing within a word
  is one step), splice, atomic save and transactional reopen.
- `src/scene.az` — the Engine ECS scene: selection, transform edits, drag, undo,
  `AZORA-SCENE 1` persistence with whole-file validation, isolated preview.
- `src/launcher.az` — version library, installation and Studio launch.
- `src/projectbrowser.az` — Studio's templates, recent projects and file picker.
- `src/intelligence.az` — structural spans; `src/main.az` the console services.
- `host/` — the C host: checked byte-buffer handles, confined project files and
  cancellable child processes. No editor or compiler logic.

Shortcuts: ⌘S save (then re-check), ⌘Z / ⇧⌘Z undo/redo, ⌘B build, ⌘R run,
⌘A / ⌘C / ⌘X / ⌘V on the source; Shift extends the selection with arrows,
Home/End and clicks; Enter keeps indentation; Tab inserts four spaces.

## Scripted sessions

`AZORA_STUDIO_SCRIPT` replays input through the same code paths as a user, so a
session can be exercised and inspected without anyone at the keyboard:

```sh
AZORA_STUDIO_SHOTS=/tmp/shots AZORA_STUDIO_SCRIPT="wait 120; action 31; shot problems; \
action 300; shot source; meta 65; shot selected; type hello; meta 90; quit" \
AZORA_STUDIO_PROJECT=/abs/project build/studio/azora-studio
```

`wait N` skips frames, `action N` fires a control by its action code, `click X Y`
hit-tests a point, `type TEXT` enters text, `key N` presses an Engine key code,
`meta N` presses it with ⌘, `shift 1` holds ⇧ until `shift 0`, `command NAME TEXT`
runs a command by its name, `shot NAME` captures the window to
`$AZORA_STUDIO_SHOTS/NAME.png` (the script waits for the capture), `quit` exits.
A command there is not is said on the console.

## Drawing streets

**World → Roads…** opens the panel. A type is picked by its picture; then
**Straight**, **Curve**, **Free**, **Grid** or **Parallel** draws with it, and
**Replace** and **Bulldoze** work on streets that are there. The street is seen in
its place while the pointer moves, with its length, slope and tightest bend, and in
red with the reason where it cannot be built. A click builds it, Escape lets go.

| | |
| --- | --- |
| ↑ ↓ | the end higher or lower: 5 m and more above the land is a bridge |
| ⇧ with Replace or Bulldoze | the whole run up to the next crossing |
| Without a tool: drag a node, its arrow | move it, raise it |
| Drag a street, or its two knobs | bend it |
| ⇧ click on a street | put a node there |
| Backspace | take away what is selected |
| Click on an intersection | its bar and its marks, see below |

Streets that cross at one height meet; one that is well above another goes over it.
**Cross-section…** opens the strips of the type: add, drag, widen, turn round,
remove, and save as a type of one's own. Every action is one undo, a grid of a
hundred streets as well. **World → Convert to Network** makes streets of the old
roads that are selected, or of all.

### Intersections

Where streets meet there is an intersection by itself, with corners, lanes to turn
and lanes that lead across. A click on its pavement shows a bar with what one most
often wants: rounder corners, **Turn lanes**, **Slip lanes**, **Curbs out**,
**Median through**, **Roundabout**, **Lanes…** and **Automatic**, which leaves all
to the streets again. The yellow marks choose one corner or one street, and the bar
is about that one then; a corner's mark can be dragged. The panel has every number,
each with **Auto**. Nothing of it has to be set.

What is set belongs to its streets: it stays when they are moved, bent or split, and
is kept where a street is taken away. Studio says so then, and the panel offers to
forget it. What has no room is said as well.

**Roundabout** among the tools makes one of the intersection or the street that is
clicked, and a second click takes it off; ↑ ↓ give it a size, and without one it is
as large as its streets need.

**Lanes…** shows which lane leads where. Drag from a lane that comes in (●) to one
that leaves (○) to connect them, and again to part them; click a connection to take
it away or to forbid the turn. A lane, its street or all of them can be automatic
again.

### Heights

A road goes with the land. Raise a hill under it with the land's own brushes and it
climbs while the brush moves, no steeper than its type allows, with cuts, banks and
walls where they are needed; the brush says how steep it gets. One undo takes back
the land and the roads. Nothing has to be opened or pressed for that.

Whoever wants a road otherwise selects it:

| | |
| --- | --- |
| Drag the arrow on a street | holds it at that height there: an orange pin |
| Drag a pin, Backspace | another height; let it go |
| **Goes with the land**, **Lock**, **Hold its middle** | for all of the street, or the stretch that is chosen |
| **On its left**, **On its right** | a bank, a wall, or as it needs |
| **One height**, among what ends go to | draws around a hill without a climb |
| **From the side…** | the road from the side |

**Road Profile** shows a street and all that goes on from it as one line: the land,
cuts and fills, slopes with their numbers, pins, locks, bridges, tunnels, and roads
above and below with the room there is. Click on the line and drag to hold a height,
drag beside it to choose a stretch, scroll to look closer. What is pointed at in one
is marked in the other.

What cannot be is refused with the reason, or listed in the panel with **Show the
next**, which goes there.

Everything there is as a command, so scripts and the assistant can do it:

| Command | |
| --- | --- |
| `roadPick street`, `roadMode Curve` | the type, the tool; `roadMode` alone puts it down |
| `roadDraw x z x z`, with more places a curve | draws |
| `roadGrid x z x z x z`, `roadBeside x z` | a grid by three corners; a street beside one |
| `roadMove x z x z`, `roadBend x z x z`, `roadSplit x z` | changes what is there |
| `roadRaise x z 6`, `roadForm Bridge`, `roadTurn x z` | height, bridge or tunnel, direction |
| `roadReplace x z`, `roadRemove x z`, `roadSelect x z` | type, bulldozer, selection |
| `roadSet lift 5`, `roadSnap grid` | numbers of the tool; what ends go to |
| `nodeSet radius 8`, `nodeSet radius auto`, `nodeStep radius -1` | a number of the selected intersection |
| `nodeToggle slip` (`waiting`, `builtOut`, `closed`, `green`) | turns one thing on, or off |
| `nodePart corner x z`, `nodePart street x z`, `nodePart` | the corner or the street that is meant, or all of it |
| `nodeAutomatic`, `nodeAutomatic all`, `nodeForget` | to the streets again; what is set for streets that are gone |
| `nodeRound`, `nodeRound x z 20` | a roundabout of it, or an intersection again |
| `nodeLanes`, `laneConnect x z x z`, `laneDisconnect x z x z` | which lane leads where |
| `laneSelect x z`, `laneForbid`, `laneAutomatic lane` (`street`, `all`) | one lane; no turn there; to the streets again |
| `sectionOpen`, `sectionCopy Name`, `sectionAdd Bike`, `sectionSet width 1.8` | the cross-section |
| `roadsConvert` | old roads into streets |
| `roadPin x z 12`, `roadLetGo x z`, `roadHold x z` | holds a height at a place, lets go of it; a node or a street stays as high as it is |
| `roadFollow x z`, `roadLock x z x z` | goes with the land again; stays as it is from here to there |
| `roadBeyond Left Wall x z x z` (`Right`, `Both`; `Bank`, `Automatic`) | what is beside a stretch |
| `roadProfile`, `profileStretch 20 80`, `profileWhole` | from the side; a stretch of it, or all |
| `roadProblem`, `roadForgetLost` | goes to the next that is wrong; forgets marks without a place |

`tests/roads.sh`, `tests/intersections.sh` and `tests/road-land.sh` drive all of this as
a person would and read the saved files. With `AZORA_STUDIO_TRACE=1` Studio prints what it says at the
bottom, and where the words of the bar are.

## Services and qualification

```sh
export AZORA_NATIVE_COMPILER=/absolute/path/to/azora.kexe
export AZORA_ENGINE_HOME=/absolute/path/to/azora-engine
bash native/tests/qualify.sh
bash native/tools/build-window.sh [studio|launcher|model-probe|workspace-probe]
```

Apple `/usr/bin/clang` is selected by default; `AZORA_CLANG` overrides it. The
installed Homebrew Clang 21.1.4 ASan runtime deadlocks during initialization on
this macOS 27 host, before application code; Apple Clang passes the sanitizer
probes. Build any window with `AZORA_STUDIO_SANITIZER_FLAGS="-fsanitize=address,undefined -g"`.

The console service uses environment-selected project/action values:

```sh
AZORA_STUDIO_PROJECT=/absolute/new/project AZORA_STUDIO_ACTION=create native/build/azora-studio-services
AZORA_STUDIO_PROJECT=/absolute/project AZORA_STUDIO_ACTION=inspect native/build/azora-studio-services
```

`create` refuses existing directories. `template` creates a project from the
selected `AZORA_STUDIO_TEMPLATE` directory. `probe` checks create/edit/undo/redo/
save/reopen and zero live host handles. `structure` emits TSV records with UTF-8
byte spans. `inspect` invokes the selected native compiler and emits its
versioned JSON diagnostic protocol. `build`/`play` pass project root and action
as argv to the native compiler without a shell; output is bounded and drained,
and cancellation kills and joins owned children. Script/JAR entry points are
rejected.

Latest evidence: [NATIVE_QUALIFICATION_2026_10_06.md](NATIVE_QUALIFICATION_2026_10_06.md)
(previous: [2026-10-05](NATIVE_QUALIFICATION_2026_10_05.md)). Installed compiler/
package selection, completion/hover/rename, arbitrary scene schemas, assets, Room
migration, plugin ABI, packaging and other platforms remain open.
