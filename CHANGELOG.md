# Changelog

Notable changes to maneki-vfx, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). [docs/versioning.md](docs/versioning.md) says what each
kind of release may change.

## [Unreleased]

## [0.2.0] - 2026-11-28

The first public release. Earlier versions were internal and were not published. It reads and writes the effect
format `maneki-vfx/0` and was tested on Godot 4.7.2 on macOS. Known limits are in [docs/limits.md](docs/limits.md).

### Added

- The effect format: 10 layer types, 19 shader nodes, 11 roles, palettes, and the events `hit_stop`, `shake` and
  `cue`. The catalog defines it; the validator reads the catalog, and the field reference and a JSON Schema are
  generated from it.
- The Godot addon: 2D and 3D players, and the game API `ManekiVfx.load_effect`, `create`, `spawn`, `warm_up`
  and `apply_glow`. Effects are cached by path, so a later spawn of the same effect costs about 1 ms.
- Effects that follow an animated model, from motion baked out of a clip (`maneki-motion/0`) or from live bones.
- 12 built-in styles and 11 style passes.
- 63 example effects.
- An effect previewer in the Godot editor: Project > Tools > Preview VFX effect.
- The agent skill and its scripts: `validate`, `render`, `movie`, `gallery`, `read-clip`, `check` and
  `install-addon`.
- `read-picture`: reads a still of a game into its background and its accents, a color per role, the pixel
  grid, outlines, edge hardness, glow and colors per shape, and drafts a house style from it with every field
  marked measured or guessed. `render.sh --reference` on a still shows the reference's region beside the effect
  at the same scale, both measured by the same code, the effect over black and white.
- The `outline` pass's `pixels`: a line that many game pixels wide, drawn on hard edges too. Pass sizes are in
  game pixels and scale with the render.
- A Claude Code plugin with two commands, `/maneki-vfx:vfx-new` and `/maneki-vfx:vfx-restyle`.
- A Gemini CLI extension with the same two commands, `/vfx-new` and `/vfx-restyle`.
- Named points: an effect declares the places its layers share (`points`), and a beam's ends, a layer's `follow`
  and a layer's `span` (a place along the segment between two points, turned along it and stretched to its
  length) name them. A game aims or shortens the whole effect with `set_point(name, position)` or keeps a point
  on a node with `bind_point(name, node)`. A `Points:` lint names beams stacked on the same ends written as
  numbers.
- Sustain windows: an intro, a loop the game holds and an outro in one effect (`sustain`). `release()`,
  `set_loops`, `hold_for`, `is_held`, the `loops` and `hold` spawn options, and the signals `sustain_started`
  and `released`. Streams keep emitting through the loop, bursts born before it live across the wraps, bursts
  inside it fire on every pass, and events inside it fire on every pass. `preview.loops` sets how many passes a
  sheet shows. `Loops:` lints name curves that jump at the wrap and layers that start or end inside the window.
- `backing` and `keep_hue` on materials and bursts: a glow that keeps its color over a bright sky instead of
  washing out to white. A `Color:` lint warns about colored additive layers over a bright `preview.background`
  and about five or more beams added on the same ends.
- `ManekiVfx.check`: checks an effect into the cache without building a player; `clear_cache` drops effects from
  it.
- `ManekiVfx.flash_scale` and `shake_scale`: one setting for every effect's screen flashes and shake, for an
  accessibility option. Screen flashes and screen layers hide with their player.
- A hidden or off-screen effect skips its per-frame work and keeps its clock (`cull`), and a visible one skips
  material and transform updates that would not change anything.
- `leave_behind` on a burst with a position curve: each particle stays where the emitter was at its birth, so a
  moving emitter leaves a wake.
- Limits a valid effect cannot pass: 128 layers, a 60 s particle lifetime and a 120 s play length are errors; a
  stream asking for more than 4,000 particles and a `Budget:` of more than 20,000 particle quads are warnings.
- Files from earlier releases keep loading. The catalog's `compat` section lists renamed and removed names and
  every format the addon reads: an old name loads with a warning that names the new one until the next minor
  release, a file of an older format is upgraded in memory, and a newer one fails naming the release that reads
  it. Style files and `assets.json` take the optional `format` tag too.
- `scripts/migrate.sh`: brings effects, styles and `assets.json` up to the project's addon, keeping each file's
  formatting. `--check` for CI; `--from <release>` keeps defaults that changed since that release.
- `install-addon.sh --update` shows the changelog between the two versions, backs up the old addon, keeps
  Godot's import files and checks your files with `migrate.sh`. It records the release it replaced in
  `addons/maneki_vfx.updated-from`, which `migrate.sh` takes as `--from` until the whole project is migrated.
  `--allow-downgrade` goes back, `--pin` and `--unpin` hold a project on its release. `check.sh` and `validate.sh` say when the skill and the project's
  addon differ, which is newer, and the command that fixes it.
- A frozen compatibility corpus, `tests/compat/0.2.0/`, that every later release must load and build the same.

[Unreleased]: https://github.com/francosae/maneki-vfx/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/francosae/maneki-vfx/releases/tag/v0.2.0
