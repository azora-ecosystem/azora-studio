# Building characters and vehicles in native Studio

Open a **3D Empty** project. **World → Life Forge** and **World → Vehicle Workshop** open dockable panels. Creation places an assembly at the camera target's X and Z on the ground plane. Move the root to reposition everything. Each creation is one Undo action.

## Life Forge

Choose **Human**, **Animal** or **Creature**. Set the proportions, limb pairs and tail segments before creating the figure. **Portrait** is the default human. It imports the textured 3D head into the project's `LifeForge` folder. Studio leaves an existing folder untouched. **Sculpted** creates a stylized face with procedural geometry. **Import Sam** adds a separate textured human with a weighted mesh and a control rig.

Sam uses the three files in `Characters/Sam` when available. Otherwise the command copies the bundled model into `LifeForgeSam` inside the project. Undo removes the scene assembly and leaves the imported assets available for reuse. Anatomy and procedural outfit presets apply to generated figures. Edit Sam through the control hierarchy.

### Portrait and speech

1. Select the rig and use **Focus face**. Drag to orbit and scroll to zoom. **Glance**, **Smile** and **Blink** write a group of keys at the current frame. The nine expression tracks can also be keyed separately. Use **Full body** to leave the close-up.
2. Choose **Edit line** on the rig, or select the speech node. Under **Speech • English**, enter a line and press Enter. Click the voice name to cycle through American female, American male and Scottish male. Set **WPM** (80–320), **Pitch** (0.6–1.6) and **Volume** (0–2). The settings also appear in **Components → Speech**. Press **Speak** to audition the line. **Stop voice** cancels the utterance and restores the underlying expression. **Auto on** plays it when the game starts.
3. The engine bundles three English [Flite](https://github.com/festvox/flite/tree/v2.2) voices. Synthesis runs on a worker and produces mono PCM plus phoneme timings. The Azora audio mixer handles resampling, gain and recording. Facial animation follows the playback cursor with up to 28 ms of anticipation. Write the dialogue in English. The synthesizer accepts up to 1,600 characters per line and does not translate text.
4. Custom portrait heads can use `SpeechPose`. For an imported skin, add **Speech • Morph response** to the corresponding sculpt controls. Specify displacement vectors for jaw opening, lip rounding and spreading. On a rigid mesh, offsets are in local mesh units. On a sculpt region, offsets are in bind-space metres.

```az
import engine.ecs
import engine.lifeforge

func greet(world: World!, actor: Entity) {
    // Use this actor's saved voice, pace, pitch and volume.
    speak(world,actor,"Hello! It's good to see you.")
}
```

A new line replaces the current line on that actor. You can override settings for a single call, for example `speak(world,actor,"Ready?",voice: .AmericanMale,pitch: 0.9)`. Call `stopSpeaking(world,actor)` to interrupt it. Selecting the rig root routes speech to its portrait head when present. The example in [tools/life-forge](tools/life-forge/README.md) shows runtime controls and asset provenance.

### Wardrobe

* Select a generated figure or one of its joints. Choose **Base**, **Shirt** or **Coat** and a fabric, then **Apply outfit to selection**. Animals and creatures offer a harness. The operation retains existing keys and can be undone as a group.
* Select a joint and use **+ Cloth** to attach an editable rigid piece. Set its transform, mesh and material in **Components**.
* On a **Life Skin** body, **+ Cloth** creates a child with **Follow Parent** enabled. Enter the garment's project-relative `.azskin`, albedo and optional surface texture. Use matching joint indices, bind coordinates and baked clip ranges. The child shares timing and pose corrections. Imported skinned clothes follow the skeleton. They still need a fitted mesh. The cloth solver currently operates on registered patterns.
* Press **Test wind** on the selected rig to preview a gust in Studio. Toggle it off to return to the scene weather. For runtime wind, add **Wind** or **Wind Zone** to the scene. The simulation also measures motion and acceleration after posing, including in-place strides.
* **Secondary motion** controls frequency, damping, response to wind, inertia and maximum travel. The solver uses two spring guides with substeps of at most 1/120 s. Portrait hair travel is measured in metres. Clothing travel is relative to each piece. Registered clothing patterns use local Y from −0.5 at the hem to +0.5 at the pinned seam. Generated shirts, coats, sleeves and trousers get independent geometry. The approximation limits inward travel but does not solve self-collision between overlapping layers.

### Posing and animation

1. Select the root and pick **Idle**, **Walk** or **Run**. Sam also has **Jump**. The root's **Life Forge • Playback** component controls clip number, duration in frames, FPS, looping and runtime playback. For a new procedural clip, use an unused clip number there.
2. Select a child in **Scene Tree**. Use **Focus face** for a close view or **Full body** to return. Sam has a hierarchy under **Sam • Pelvis** and facial controls under **Expressions**.
3. Scrub by one or ten frames or jump to a marked key. **Load pose** copies the sampled transform into the selected node. Adjust local rotation in Life Forge or position and scale in **Components**, then press **Set key**. **Delete key** affects only the selected track, frame and clip.
4. Choose **Smooth**, **Linear** or **Hold** in the joint component. Rotations use quaternion interpolation. **Play** previews the selected rig. **Rest** ends the preview. The temporary pose is restored after each draw.
5. For a custom hierarchy, select an existing transform and use **Bind**, then **+ Joint**. On a skin or skin joint this creates an indexed control. Set its index, count and pivot in the mesh's original coordinates. Give each control a distinct range. Descendants inherit parent corrections. The bundled rig groups the three segments of each finger.
6. On a skin, use **+ Sculpt region** to define a bind-space center and ellipsoid radii. Select its node, nudge by 1 mm or edit the translation, and key the result. A zero translation leaves the mesh unchanged. The renderer uses up to 64 displaced regions per actor. These corrections and joint controls are layered over baked animation without modifying shared mesh data.

### Limb targets and timing

* On a generated figure, choose **Select next IK target** to cycle between ankles and wrists. Scrub to a frame. Drag an axis or plane of the **Move** handle directly in the viewport. Release to key the two joint rotations as a single Undo step. The **X/Y/Z** buttons also key the pose in steps of 2.5 cm along the axes of the upper bone's parent. The solver limits reach to the original bone lengths.
* Adjust **Pole** on the target to change the bend direction. For a custom chain, add **Two-bone IK** to the last of three enabled transform joints and keep the upper joint's scale uniform. Sam's indexed skin controls use manual rotation. Choose **Rest** to return to regular transform handles.
* Use **Copy rig pose** while previewing to copy all enabled joint transforms at the displayed frame. At rest it copies the editable transforms. Choose another frame or clip on that rig, then use **Paste & key**. This replaces keys at the destination in one undoable operation. The clipboard stores scene joint transforms and facial controls. Baked skin palettes remain in the asset.
* Click a key marker on a joint, then **Move key −1** or **Move key +1** to retime it. Moving a key stops at clip boundaries and occupied frames.

Custom skins need existing weights and palettes in Azora's AZS1 format. This workflow does not automatically infer arbitrary skeletons, generate skin weights, retarget foreign animation files or simulate fabric.

## Vehicle Workshop

Choose a car with 3–16 wheels, a bicycle, motorcycle, boat, helicopter or plane. For wheeled vehicles set wheelbase and radius before creation. Car settings include track width and suspension. Change the materials and geometry on the children and handling on the root. Recreate an assembly to change its wheel count or chassis layout.

* **W/S** control drive or throttle and **A/D** steer or yaw. **Space** brakes on the ground and cuts helicopter thrust.
* Use **E/Q** for collective on a helicopter or pitch on a plane. The left and right arrows bank aircraft. **Tab** cycles keyboard pilots. In 3D Empty the camera follows the active pilot. Turn off **Keyboard** for a scripted vehicle and supply its `PilotInput`.
* The workshop supplies a fallback ground plane or water level when no landscape or sea is available. The helicopter uses a simplified lift and drag model. Place aircraft in a project with sufficient room to fly.

### Creating assemblies in code

The scene game runtime includes the workshop and Life Forge. In an Azora project using `azora-game`, a startup system can create both.

```az
import std.traits
import engine.core
import engine.scene
import engine.ecs
import engine.game
import engine.vehicles.workshop
import engine.lifeforge

@System(phase: .Startup)
func createExamples(world: World!) {
    buildVehicle(world,.(3.0,0.0,0.0),.Car,.(wheels: 6,wheelbaseScale: 1.45))
    buildLife(world,.(-2.0,0.0,0.0),.(kind: .Human,face: .Oval,outfit: .Coat))
}
```

## Enums and scenes

Inspectable options are typed enums, including `VehicleKind.Car`, `CameraProjection.Orthographic` and `RigInterpolation.Smooth`. With the imports from the previous example, annotate a custom Int-valued enum with `@SceneEnum` and number its cases consecutively from zero. The Inspector cycles through them and stores their names. The integer values drive checked iteration and GPU encoding.

```az
@SceneEnum
enum DriveMode: Int { Road(0) Track(1) }

@Component
@Inspectable(title: "Drive mode")
pack DriveSettings derives Clone {
    var mode: DriveMode = .Road
}
```

The included scenes and creation presets use named cases. For example, a camera stores `"projection": "Orthographic"`. Outside projects that still use numbers need conversion before opening and saving them. Unknown values fall back to the component default.

## ChatGPT

Open **Window → ChatGPT • Astra**. Studio starts the local Codex CLI for each request with GPT-6.3 Astra and the selected **Medium**, **High** or **XHigh** reasoning level. Use `codex login` with an eligible ChatGPT account or configure Codex for API billing. Set `AZORA_CODEX_BIN` to an absolute executable path for a custom installation. Studio uses that account's access and limits. It does not collect payment or store API keys.

**Send** shares the chat history and the selected object's name and local transform. Studio requests a structured proposal. The CLI runs in a temporary directory with a read-only sandbox and shell tools disabled. The model can propose primitives, vehicles, characters, transforms, paint and a project build. **Apply changes** runs the validated operations in Studio. Review the list first, especially a build, which saves the scene and invokes the project's normal build process. Scene edits support Undo. **New chat** clears the local conversation.

## Verification

Run the following from `azora-studio/native`. The GUI test expects a development build. Set `AZORA_STUDIO_BUILD_DIR` when using a custom build location.

```sh
bash tests/templates.sh
bash tests/motion.sh
bash tests/racing.sh
bash tests/forge.sh
# This test plays an English line and captures the engine mixer and Studio viewport.
bash tests/portrait.sh
```

The last test uses a local CLI fixture and sends no model requests. The engine's `tests/forge` also covers enum round trips, wheel layouts, pilot switching, takeoff and landing, wardrobe edits, animation sampling, limb reach and pole direction, skin palettes and face controls.
