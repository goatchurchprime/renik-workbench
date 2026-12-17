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

The installed directory is `res://addons/renik`. It contains only the solver scripts, Godot UIDs and licence. The host provides the skeleton and tracking targets. Install only one copy of RenIK because the scripts register global Godot classes.

## Solver provenance

The initial snapshot comes from [V-Sekai/renik at 9d6cbc9](https://github.com/V-Sekai/renik/tree/9d6cbc9c1ea55f4b13e42fad3b4514a4ddc3266f) on the `gdscript` branch. Commit `3c9fbd0` preserves the original five scripts and UIDs. The sole solver change since that snapshot is in `interpolate_transforms()` in [renik_placement.gd](addons/renik/renik_placement.gd#L328). The right foot now checks its own placement flag. Review the complete solver diff with `git diff 3c9fbd0 -- addons/renik`. The upstream example rig and sample models are omitted. Test changes here before updating the consumer's commit pin.

## Inspect the workbench

Open [workbench.tscn](workbench.tscn) in the 3D editor. Select **ThreePointInput** in the scene tree and press **F** to frame it. Drag the group along the floor to move all three targets together. Move **Head**, **LeftHand** or **RightHand** separately to test reach. The editor preview runs Test-Kun against those markers. It uses no walking generator or controller data. Saving persists the marker transforms. The preview skeleton is temporary. F5 uses the selected runtime source independently of those marker edits.

The main scene owns the camera, lights, environment, floor collider and overlay. Open the scene instances under **Interface** to edit [view and source controls](workbench/view_controls.tscn), [PC input](workbench/walking_controls.tscn), [placement and gait controls](workbench/placement_controls.tscn) or [playback](workbench/playback_controls.tscn).

## Follow a pose through the code

| Owner | Code | Responsibility |
| --- | --- | --- |
| Workbench | [`_load_rig` and `_setup`](workbench.gd#L238) | Build the calculation skeleton from avatar proportions, align the axes, create six goals and configure the modifiers for manual solving. |
| Workbench | [`_sample` and `_desktop_targets`](workbench.gd#L351) | Read recorded inputs or synthesize desktop motion. The workbench generates the trajectory, arm swing, head bob and tilt. It uses the previous RenIK gait phase to time the swing. |
| Workbench | [`_write_targets`](workbench.gd#L408) | Scale input positions, apply rest orientation offsets, write head and wrist goals and select tracked ankles individually. |
| RenIK | [`update_placement`](addons/renik/renik_placement.gd#L334) | Raycast the scene, run the gait and contact state, generate enabled foot goals and infer the hip goal. |
| RenIK, called by the workbench | [`_advance`](workbench.gd#L425) | Apply the placement targets, solve the spine, then solve both arms and legs. |
| Workbench | [`_pose`](workbench.gd#L476) | Convert solved rotations into the skin's bone axes and copy hip translation. TaliVali's extra hock keeps its rest bend. Godot spring bones can subsequently animate the tail and ears. |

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

The last command requires local captures. Checks exercise both rigs, seek repeatability, the independent placement flags, a 20 cm floor rise, each recorded walk frame and all supplied floor poses. The walk check toggles one foot every 90 frames and verifies the selected target positions and rotations. The skin mismatch compares six joint positions on the displayed rig to their solved positions. Look for `Workbench checks passed` and inspect the pose classifications.

## Credits and redistribution

- [Test-Kun by Kana Fuyuko](https://github.com/GodotVR/godot_openxr_vendors/tree/5dcf6e9d409692b1d3b62cab5621998e7251c06f/samples/body-tracking-sample/assets/test_kun) is public domain per the included Thank You.txt. The unused thumbnail was omitted.
- [TaliVali by Mero and Talii](https://featherpile.awawi.nexus/talivali/) is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Avali species by Cutesune/RyuujinZERO. The GLB is adapted from the v1 r5 VRChat package's Tavali rigg v4 FBX and base colour maps. Changes include doubled scale, baked object transforms, reduced textures, simplified materials, four weights per vertex and removal of facial morphs and the eye glass overlay. Retain this credit and licence link when sharing.
- RenIK is distributed under the [MIT licence](addons/renik/LICENSE.txt). Keep the included copyright and permission notice with the solver.
