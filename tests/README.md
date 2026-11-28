# maneki-vfx tests

Run everything from the folder with `project.godot`. CI runs the unit tests on every pull request and every push
to `main`. Run the render smoke yourself when a change can alter what an effect draws; the rest are by hand.

## Unit tests (headless, no GPU)

    godot --headless --path . --script res://tests/run_tests.gd
    godot --headless --path . --script res://tests/run_tests.gd -- --filter core.test_seek

There are 552 tests. One line per test, `ok <file>.<test>`, `FAIL <file>.<test>: <expected vs got>` or
`skip <file>.<test>: <reason>`, then a summary. It exits 0 only when no test fails. A test also fails if it raised a script error, or made Godot log an engine error it did
not declare. `--filter` keeps the tests whose name contains the text.

Most of the time goes to the clip reader's tests, which encode clips with ffmpeg. Without ffmpeg they check the
missing-ffmpeg message instead and print `skip`. Headless Godot does not compile shaders, so these tests check
shader text, not that it compiles.

Each file in `tests/unit/` is a set of static `test_` functions; add one and the runner finds it. `tests/lib/`
holds the checks (`t.gd`), shared helpers (`fx.gd`), the error catcher, and `particle_port.gd`, a GDScript copy
of the particle shader's motion that the particle tests run.

| Area | Files |
|---|---|
| The game API | `game_api` (`spawn` and `create` on bad input, `spawn`'s `at` in each type, the previewer's list of examples, `check` builds no node, a loaded player freed leaves nothing), `effect_cache` (a cached effect builds what a fresh one does, an edited file is read again, the warm-up) |
| Format and validator | `values`, `spec_defaults`, `spec_errors`, `spec_time`, `inputs`, `lint`, `render_tool`; `files` (every spec and style on disk validates and plays under every style, every example still validates when copied into another folder), `catalog`, `package` (every copy of the version agrees, the addon carries `LICENSE`, and `catalog.md` and the JSON Schema are current) |
| Shaders and layers | `compiler`, `parity` (the experimental HLSL copy declares the same functions as the GLSL library), `core` (seek is pure, lifetimes, hit-stop, events), `geometry`, `draw_order`, `beam_light_screen_decal`, `flipbook_depth_fade`, `strip` |
| Particles | `leave_behind` (a particle stays where the emitter was at its birth, through the real uniforms; nothing changes without it; the validator says when it does nothing), `burst` (the formula against exact motion), `particles_motion`, `particles_ground`, `particles_children`, `particles_volume`, `particles_spec`, `particles_players` (seeking shows what playing shows) |
| Following a model | `follow`, `anchor_bursts`, `anchor_beams`, `surface_bake` |
| Limits | `budget` (128 layers, and a 20,000-layer file stops at the count; a 60 s lifetime and a 120 s play length; the stream cap and the `Budget:` warnings) |
| Per-frame work | `per_frame` (a hidden effect skips its layers and shows exactly a fresh player's frame when shown again; an effect behind the camera still fires its events and finishes; points moved into view keep it on screen, and so does one beam's end moved with `set_point(layer, end, at)`; a 2D effect in a `CanvasLayer` is culled by its place on screen, not the world camera's, and centers its screen flash there; an effect built off screen sets up every layer first, so its lights never shine at Godot's defaults; a `dim` keeps fading off screen; the cull sphere holds what every example and fixture draws, and big meshes, trails, particles, children, decals, jagged beams and stretched spans on a small preview; a stopped effect catches up once seen, and so does one the camera turns to later in the frame; a layer node hidden from outside is shown again by the next frame) |
| Accessibility | `accessibility` (screen flashes and screen layers hide with their player or an ancestor, in 2D and 3D; `flash_scale` and `shake_scale` scale every flash, shake signal and camera offset) |
| Bright backgrounds | `over_bright` (no field, no change to any shader; backing premultiplies in 2D, 3D and bursts and keeps a style's passes; keep_hue limits the brightest channel; the `Color:` lints) |
| Held effects | `sustain` (the window validates, the clock maps play time through passes and hit-stops, one pass draws what the effect as written draws, a held effect seeks purely, streams, intro bursts and window bursts across the wrap, release, events and signals, a `set_loops` or `hold_for` that lands before the pass under way ends it as `release()` does, spawn options, the `Loops:` and `Timing:` lints) |
| Named points | `points` (the laser aims as a unit the way a game aims it; anchors with no motion point to points; points validate, every layer on a point moves with it in world space, the one-beam call still wins, a point bound to a node tracks it and stays where a freed node last was, the one-beam call warns on a wrong layer or end, span places, turns and stretches a layer in 2D and 3D, a stretched burst stretches its emitter, the `Points:` lint) |
| Styles | `style`, `style_roles` (pass code: game pixels that scale with the render, the pixel outline's reads round each pixel), `style_rules` (each rule trips once, naming the field), `outline` (the validator flags a band outline on hard edges and a dark line drawn with add), `toon_glow` |
| References and gallery | `clip_reader` (synthetic clips with known answers), `picture_reader` (synthetic pictures with known answers: a ground, accents at 2% of the pixels, a pixel grid, an outline, with and without bloom; a region; the draft style's measured and guessed notes; a gray ramp, a color ramp, a banded sky and their JPEGs have no grid; pixel art at 2.5x, as a JPEG and on a flat ground reads its own pixel; a doubtful grid leaves pixelate out of the draft; bright squares on a dark ground have no outline; a GIF says why it is not read), `reference_sheet` (frame numbers read from JSON, color and alpha from black and white, one scale for both crops, only comparable numbers), `gallery` |
| Docs | `docs_code` (every `gdscript` block in the README, `docs/`, the skill and its references compiles in a script that extends Node3D, statements wrapped in a function; the pasted install prompt keeps lines of 112 characters or fewer, as `docs/index.html` shows it; no gdscript, sh or shader block carries a comment) |
| Install and agents | `install` (`tools/install.gd` on a scratch project: what it adds, an unknown option, Windows line ends), `agents` (`gemini-extension.json` and `commands/*.toml` match what `tools/gen_agents.gd` writes) |
| Compatibility | `compat` (renamed and removed names warn, then fail, naming the new one; kinds, options, styles and manifests; older and newer format tags; pinned defaults; a rename chain goes straight to the newest name; a removed layer type is left out with its note, then fails; the catalog's `compat` table is sound), `migrate` (rewrites keep formatting, line ends, a byte order mark and key order; tags move; removals; conflicts; a second run changes nothing; the command line; `--write` without `--from` refuses when a default changed, and takes the release the installer recorded until the whole project is migrated), `compat_corpus` (every frozen corpus in `tests/compat/` is unchanged, covers its catalog, loads, builds and builds the same numbers; each built-in style, by name and as the frozen copy, keeps its values and builds the two style probes the same; the look set holds every layer type, flash mode, event and feature; the catalog keeps every name and default unless it records the change; an unrecorded rename or default change is caught), `api_surface` (the 0.2.0 game API, settings, spawn options, player methods, properties and signals, scripts and flags are all there; the list matches `docs/versioning.md` and every script's usage) |

## The scripts (headless)

    tests/scripts_test.sh

Installs the addon into a scratch project, updates it to a fake next release that renames a field and changes a
default, follows the validator's advice (the recorded release carries `--from`), runs the migration it suggests, refuses and then allows a downgrade, pins and unpins, and checks the
version notice and `mvfx_vercmp`. One line per check and a summary; exit 0 when all pass. `GODOT_BIN` picks the
binary. CI runs it on Linux, macOS and Windows.

## Render smoke (needs a display and a GPU)

    tests/render_smoke.sh [--out DIR] [--style NAME] [--only SUBSTRING]

Renders every spec under `tests/fixtures` (except `lint/`) and `addons/maneki_vfx/examples`: 82 specs, 63
examples and 19 fixtures, a few seconds each, one small window each. A spec fails when its report says
`ok: false`, Godot printed an `ERROR` line (other than the leak notices at exit), the sheet is missing or under
20 KB, every frame is empty, or the render ran past `MVFX_TIMEOUT` seconds (default 120). Sheets and logs go to
`--out` (default: a new temp folder), each named by the spec's path. `GODOT=<path>` picks the binary.

## By hand

- **The particle shader on the GPU** (needs a display). Checks what the GPU draws, one particle per case,
  against the GDScript port, to 1.5 px:

      godot --path . --script res://tests/fixtures/particles/gpu_check.gd

- **A live binding against the baked motion** (headless). A game-like scene plays the fixture rig's slash, binds
  the effect to the skeleton, and measures the live trail against the baked one every frame. `--fixed-fps 60`
  steps the clock as a game at 60 fps does; without it the scene says the trail cuts across the arc, and fails:

      godot --headless --path . --fixed-fps 60 res://tests/fixtures/follow/live_test.tscn -- --check

- **Regenerating the fixtures' files.** Scripts in the repository make them: `fixtures/follow/make_rig.gd` writes
  `swing_rig.glb` (a mannequin of boxes holding a sword), `fixtures/particles/make_textures.gd` the flipbook, `fixtures/user_project/make_textures.gd` the user
  project's textures. The addon's kit textures and flipbooks come from `addons/maneki_vfx/tools/make_kit.gd` and
  `make_flipbooks.gd`. Run one with `godot --headless --path . --script res://<path>`.

## Fixtures

- `all_layers_2d.vfx.json`, `all_layers_3d.vfx.json`: `mesh_shell`, `sprite`, `burst`, `trail`, `screen_flash`
  in all five modes, and `distortion` in `radial` mode (the examples use `wobble`). `layers/`: `beam`, `light`,
  `screen` and `decal`.
- `follow/`: the rig; four motion files (the rig's slash; the slash with the left hand, the head and the blade
  tip; the idle with 96 points baked over the body; the KayKit Rogue's slash, whose model is not in the
  repository); five specs (a blade trail, sparks behind the blade, an aura off the body, a tether beam, the
  Rogue's knife slash); the live scene.
- `particles/`: a ground-and-children spec, a 2D flipbook spec, a moving emitter with and without `leave_behind`, the GPU check.
- `over_bright/`: an orange hit over a pale sky in 2D and 3D, with `backing` and `keep_hue` on sprites, a ring and
  bursts.
- `style_probe_3d.vfx.json`, `style_probe_2d.vfx.json`: one layer per role, a shake, a hit-stop and a screen
  flash; the compatibility corpus applies every built-in style to them.
- `reference/`: the clip maker and a clip with its spec.
- `user_project/`: a project with its own `vfx/assets.json`, textures and shader node.
- `lint/`: one spec per polish lint (validated, never rendered).
