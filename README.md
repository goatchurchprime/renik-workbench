# RenIK Workbench

Open `project.godot` in Godot 4.7 and press F5. The solver is included in [addons/renik](addons/renik). No dependency install or editor plugin is needed to run the workbench. Tested with Godot 4.7.2.

## Install the solver in another Godot project

Add this entry inside the consumer's `addons` object in `addons.jsonc`. Replace the placeholder with the full Git commit ID of the workbench revision you tested. Run `dotnet tool run godotenv addons install` in that consumer project.

```json
"renik": {
  "url": "https://github.com/goatchurchprime/renik-workbench.git",
  "source": "remote",
  "checkout": "<full-workbench-commit-id>",
  "subfolder": "addons/renik"
}
```

The installed directory is `res://addons/renik`. It includes the workbench-owned RenIKSolver scene, wrapper and RenIKAvatar adapter alongside the five vendored RenIK scripts, UIDs and licence. The host provides the skeleton and tracking targets. Install only one copy of RenIK because the scripts register global Godot classes.

## Solver provenance

The initial snapshot comes from [V-Sekai/renik at 9d6cbc9](https://github.com/V-Sekai/renik/tree/9d6cbc9c1ea55f4b13e42fad3b4514a4ddc3266f) on the `gdscript` branch. Commit `3c9fbd0` preserves the original five scripts and UIDs. The sole solver change since that snapshot is in `interpolate_transforms()` in [renik_placement.gd](addons/renik/renik_placement.gd#L328). The right foot now checks its own placement flag. Review the complete solver diff with `git diff 3c9fbd0 -- 'addons/renik/renik_*.gd'`. The upstream example rig and sample models are omitted. Test changes here before updating the consumer's commit pin.

## Inspect the workbench

Open [workbench.tscn](workbench.tscn) in the 3D editor. Select **ThreePointInput** in the scene tree and press **F** to frame it. Drag the group along the floor to move all three targets together. Move **Head**, **LeftHand** or **RightHand** separately to test reach. The editor preview runs Test-Kun against those markers. If Test-Kun is absent, the editor and player start with TaliVali. It uses no walking generator or controller data. Saving persists the marker transforms. The preview skeleton is temporary. F5 uses the selected runtime source independently of those marker edits.

The main scene owns the camera, lights, environment, floor collider and overlay. Open the scene instances under **Interface** to edit [view and source controls](workbench/view_controls.tscn), [PC input](workbench/walking_controls.tscn), [placement and gait controls](workbench/placement_controls.tscn) or [playback](workbench/playback_controls.tscn).

## Explicit solver scene

Open [RenIKSolver.tscn](addons/renik/RenIKSolver.tscn) to inspect the six goals, placement, spine and four limbs. The [wrapper](addons/renik/RenIKSolver.gd) ships in the same GodotEnv package. The [avatar adapter](addons/renik/RenIKAvatar.gd) prepares a calculation skeleton and converts the resulting pose back to the original skeleton. The workbench supplies the avatar-specific bone names, hock setting, tracking calibration and demo assets.

Create one adapter per imported skeleton. It uses Godot’s `SkeletonProfileHumanoid` for reference directions and the selected avatar for joint positions. Thumb axes retain their imported orientation because the profile rounds those directions. No reference model is loaded. The adapter expects parents before children and the first child of each limb bone to continue the chain. The wrist offset calculation uses the index and little finger proximal joints.

The calculation skeleton has one extra root. Keep the original bone order when copying back. Pose application writes all local rotations and the hips position, leaving bone lengths and scales intact. Apply any separate finger animation after this step.

```gdscript
# Once per avatar, before adding the solver to the scene tree
var solver = preload("res://addons/renik/RenIKSolver.tscn").instantiate()
solver.initialize(prepared_skeleton)
add_child(solver)

# Once per input sample, while physics space is accessible
var pose = solver.solve(delta, head, left_hand, right_hand, left_foot, right_foot)
```

Use a fresh instance for a new avatar or to reset gait history. Initialization copies the prepared skeleton's local transform, bone names, hierarchy and rest transforms. It expects RenIK-compatible names and axes. The workbench prepares that rig in the solver parent's coordinate frame. Placement measures the bones when it enters the tree.

Supply world-space bone transforms and elapsed seconds. Omit either ankle or pass `null` for procedural placement on that side. The returned `Skeleton3D` belongs to the solver and is reused on the next call. Read or copy its pose immediately. Placement needs a physics world for ground queries. Preserve the source cadence when replaying because some gait increments depend on the number of calls.

## Follow a pose through the code

| Owner | Code | Responsibility |
| --- | --- | --- |
| Workbench | [`_load_rig`](workbench.gd#L217) and [`_setup`](workbench.gd#L100) | Supply the bone mapping and initialize a fresh solver. Inspect internal nodes for tuning and debug overlays. |
| Avatar adapter | [`_prepare`](addons/renik/RenIKAvatar.gd#L11) | Align the rest axes, preserve the avatar’s proportions and cache the inverse corrections. |
| Workbench | [`_sample` and `_desktop_targets`](workbench.gd#L299) | Read recorded inputs or synthesize desktop motion. The workbench generates the trajectory, arm swing, head bob and tilt. It uses the previous RenIK gait phase to time the swing. |
| Workbench | [`_advance`](workbench.gd#L368) | Scale input positions, apply rest orientation offsets, select tracked ankles and call the solver. |
| Wrapper | [`solve`](addons/renik/RenIKSolver.gd#L32) | Write goals, call placement, apply its results and invoke RenIK's spine, arms and legs in order. |
| RenIK | [`update_placement`](addons/renik/renik_placement.gd#L334) | Raycast the scene, run the gait and contact state, generate enabled foot goals and infer the hip goal. |
| Avatar adapter | [`_apply_pose`](addons/renik/RenIKAvatar.gd#L62) called by [`_pose`](workbench.gd#L419) | Convert solved rotations into the skin's bone axes and copy hip translation. TaliVali's extra hock keeps its rest bend. Godot spring bones can subsequently animate the tail and ears. |

**Target source and constraint strength are different.** Both recorded and generated wrists are active IK goals. Zero PC swing still supplies wrist targets. A disabled ankle tracker hands that target to procedural placement. The error lines show the distance from each goal to the solved joint. The workbench has no free-arm mode or fingertip contact solver. The scene floor moves the collider, while the solver's ankle clearance is calibrated per avatar.

The workbench passes transforms directly. GenericXRWorld uses `XRBodyTracker` as its application interchange format. The editor preview and desktop motion generator are outside the installed addon.

## Review motion

- Choose Test-Kun or TaliVali at the top right. Switch during playback to compare the same input. Ankle clearance recalibrates for each rig. **Floor height (m)** moves the collision plane and grid while keeping the head and hand targets fixed. Raise it to see the knees bend.
- Walking samples steering at 60 Hz. Drag speed through zero, steer, stop or reverse. Scrub to replay earlier inputs. Changing steering rewrites future inputs. Replay restarts walking with the current controls.
- The source menu also offers sway and an eight-second synthetic turn and reversal. Drag to orbit, scroll to zoom, press Space to pause and use the arrow keys to step.
- **Open…** reads a local SteamVR observation log (`.xrhlog`) or a Quest floor capture (`.json`). The walk replaces the synthetic replay until restart. Full walk and 8 s loop operate on the replay. Quest captures appear as individual held poses. Keep recordings outside the project.
- Head and hands drive the default solve. On an October recording, use **SlimeVR L** and **SlimeVR R** independently, including while paused. Blue ankle targets use tracking, gold uses RenIK. Missing samples fall back to placement on that side. Switching is immediate. Each ankle’s first valid sample is assumed to be standing, and subsequent lift is measured from that height relative to the movable floor. No hip or knee trackers are used.
- Grip offsets match the original walking capture. The first Quest pose is the standing reference. Ankle errors compare the rig to the selected goals, so small values alone cannot establish realistic foot placement. A legs-forward seat can be classified as lying.
- TaliVali uses a two-link proxy with the hock held at its rest angle. Tail and four ear chains use Godot springs. This approximation leaves the hock without independent control.

## Checks

From the workbench directory run

```sh
godot4 --headless --import
godot4 --headless -- --check
godot4 --headless -- --check /absolute/path/to/walk.xrhlog /absolute/path/to/floor.json
```

The checks exercise both bundled avatars and require both models. The last command also requires local captures. Checks verify that solver bones, targets and gait stay unchanged between calls across physics and process frames. They also exercise both rigs, seek repeatability, the independent placement flags, a 20 cm floor rise, each recorded walk frame and all supplied floor poses. The walk check toggles one foot every 90 frames and verifies the selected target positions and rotations. The skin mismatch compares six joint positions on the displayed rig to their solved positions. Look for `Workbench checks passed` and inspect the pose classifications.

## Credits and redistribution

- [Test-Kun by Kana Fuyuko](https://github.com/GodotVR/godot_openxr_vendors/tree/5dcf6e9d409692b1d3b62cab5621998e7251c06f/samples/body-tracking-sample/assets/test_kun) is public domain per the included Thank You.txt. The unused thumbnail was omitted.
- [TaliVali by Mero and Talii](https://featherpile.awawi.nexus/talivali/) is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Avali species by Cutesune/RyuujinZERO. The GLB is adapted from the v1 r5 VRChat package's Tavali rigg v4 FBX and base colour maps. Changes include doubled scale, baked object transforms, reduced textures, simplified materials, four weights per vertex and removal of facial morphs and the eye glass overlay. Retain this credit and licence link when sharing.
- RenIK is distributed under the [MIT licence](addons/renik/LICENSE.txt). Keep the included copyright and permission notice with the solver.
