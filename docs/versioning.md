# Versions and compatibility

What a maneki-vfx release promises, and what holds each promise. To update a project, read
[updating.md](updating.md).

## One version

The addon, the skill, the Claude Code plugin and its commands share one version and ship together. Versions
follow [Semantic Versioning](https://semver.org/).

- Every copy of the version agrees: `tests/unit/package.gd` fails when one differs, and `tools/release.sh` sets
  them all.
- Each release has a dated section in [CHANGELOG.md](../CHANGELOG.md): `tools/release.sh` refuses a release
  without one.
- When a project's addon and the skill differ, the skill says which side is newer and the one command that fixes
  it: `scripts/check.sh` as a warning, and `scripts/validate.sh` (which `render.sh` runs first) as one notice per
  version pair, and again whenever a file fails. A project pinned to a release (`install-addon.sh --pin`) is not
  nagged. `tests/scripts_test.sh` checks the notice.

## What a release may change, before 1.0

A **patch release** (0.2.0 to 0.2.1) fixes bugs and may add things. It does not:

- **Make a file that loaded stop loading.** Every release freezes a corpus in `tests/compat/<version>/`: every
  example, test fixture, built-in style and `assets.json` of that release, plus generated files, so that every
  layer type, node, role, pass, field, option and ease of its catalog appears at least once
  (`tests/unit/compat_corpus.gd` checks that coverage against the catalog the corpus was frozen with). Every later
  release must load, validate and build all of them. The same test fails when the catalog drops a field, an
  option or a kind of an earlier release, makes a field required, or changes a default, unless the catalog's
  `compat` section records the change. `tools/release.sh` refuses a patch release that records a rename, a
  removal or a changed default.
- **Change what a valid effect builds, unless the changelog says so.** The corpus keeps, as numbers, what its
  effects build: for the smallest effect with each layer type, screen flash mode, trail path, event and feature
  (a held effect, `backing`, `keep_hue`, `leave_behind`, points, `span`, `follow`, child bursts, a loop, an
  effect's own style), the shader text's hash and every visible layer's shader parameters, transform and light
  values, and the camera shake, at three fixed times; and the length of every corpus effect. For each built-in
  style it keeps the style's own values and what it builds on two probes (`tests/fixtures/style_probe_3d` and
  `style_probe_2d`: one layer per role, a shake, a hit-stop and a screen flash). `tests/unit/compat_corpus.gd`
  rebuilds them and fails on a difference, and it applies each built-in style both by name, as an effect that
  names it does, and from the corpus's copy. A meant difference is declared in
  `tests/compat/look-changes.json`, and `tools/release.sh` then wants the changelog to name the effect. These are
  numbers from a headless build, not pixels: a change in Godot's renderer is not caught.
- **Remove a part of the game API or a script's flag** (the list is under "What the promise covers").
  `tests/unit/api_surface.gd` holds the 0.2.0 list and fails when a name in it is gone, when an option stops
  working, when a script or a flag is added without joining the list, or when the list and this page disagree.

A **minor release** (0.2 to 0.3) may do those things, and the changelog lists each under "Breaking", with the
edit to make: `tools/release.sh` refuses a minor release without a Breaking list or the words "No breaking
changes", and refuses one whose section does not name every rename, removal and changed default the catalog
records for it.

- **A renamed or removed name keeps working until the next minor release.** A file that uses it loads, with one
  warning that names the new field (or says what replaces a removed one) and how to fix the file. A removed
  layer type, node, event or pass is left out of the file meanwhile; a removed mesh shape or path type cannot
  be, so it is an error that says what replaces it. A name renamed twice (a to b, then b to c) goes straight to
  the newest. From the next minor release on, the same name is an error that still names the new field. The
  catalog's `compat.renames` table drives both; `runtime/compat.gd` applies it and `tests/unit/compat.gd` tests
  it.
- **A changed default is recorded with its old value** in `compat.defaults`. `scripts/migrate.sh --write --from
  <your old release>` writes the old value into the files that relied on it, so they build as they did.
  `install-addon.sh --update` records the old release in `addons/maneki_vfx.updated-from`: `migrate.sh` takes it
  as `--from` and deletes it once the whole project is migrated, and `validate.sh` and `check.sh` print a notice
  while it is there. Without `--from` or a record, `migrate.sh --write` refuses when the catalog records a
  changed default, and the validator's advice asks for `--from` (`tests/unit/migrate.gd`,
  `tests/scripts_test.sh`).
- **`scripts/migrate.sh`** rewrites old names, deletes removed fields, moves the format tag forward and, with
  `--from`, writes out changed defaults. It keeps each file's formatting, key order, line ends and byte order
  mark, prints every change, writes nothing without `--write`, exits 1 under `--check` when a file would change,
  and changes nothing the second time (`tests/unit/migrate.gd`).

From 1.0 on, only a major release may break the format or the game API, and a renamed name keeps working until
the next major release: `compat.gd` already gives a rename from 1.0 on that longer grace.

## The format tag

Effects, style files and `assets.json` take an optional `"format": "maneki-vfx/<n>"`. A file without one is
`maneki-vfx/0`. Every release so far reads and writes `maneki-vfx/0`.

- The addon reads every format its catalog lists in `compat.formats`. A file of an older one is upgraded in
  memory, with a warning that says how to convert it (`scripts/migrate.sh --write`).
- A file of a newer format fails with an error that names the release that reads it, and how to update: format
  `n` is read by maneki-vfx `n.0` and later.
- `tests/unit/compat.gd` proves both with a fixture catalog that writes `maneki-vfx/1`.

Motion files carry `"format": "maneki-motion/0"`, which `tools/bake_motion.gd` writes. The tag is required, and
the reader accepts only that one.

## What the promise covers

- The game API: `ManekiVfx.check`, `load_effect`, `create`, `spawn`, `warm_up`, `apply_glow` and `clear_cache`, the
  `flash_scale` and `shake_scale` settings, their `style`, `seed` and `cache` options, the `VERSION` constant, and
  the `ok`, `errors`, `warnings`, `godot_only` and `player` keys of what `load_effect` returns. On a player: the
  methods `play`, `stop`, `seek`, `is_playing`, `time`, `duration`, `spec`, `bind_skeleton`, `bind_anchor`,
  `unbind`, `set_point`, `bind_point`, `release`, `set_loops`, `hold_for` and `is_held`; the properties `speed`,
  `autofree`, `drive_camera` and `cull`; the signals `finished`, `hit_stop`, `shake`, `cue`, `sustain_started` and
  `released`; the `loops` and `hold` options.
- The files you write: effects (every field in the [catalog](../skills/maneki-vfx/references/catalog.md)), style
  files and `vfx/assets.json`. Motion files load through the effects that use them, and the corpus holds some.
- The scripts in `skills/maneki-vfx/scripts/`: their names and the flags their `-h` lists. Their exit codes are
  0 success, 1 a failed check or render, 2 could not run; `tests/scripts_test.sh` checks them for
  `install-addon.sh`, `migrate.sh` and `validate.sh`.
- The plugin's name, `maneki-vfx`, and its commands `/maneki-vfx:vfx-new` and `/maneki-vfx:vfx-restyle`.

Not covered, and free to change in any release:

- Everything under `addons/maneki_vfx/runtime/` and `addons/maneki_vfx/tools/`; a player's `core`, `points` and
  `setup()`; any key or member whose name starts with `_`.
- The wording of validator errors and lint warnings, and the contents of `MVFX_REPORT` lines and clip reports.
- The example effects. Copy one into your own `vfx/` folder rather than playing it from `addons/maneki_vfx/`.
- Everything in `experimental/`, such as the HLSL node library, which has never been compiled.
- Pixels: renders are not compared from one release to the next.

## Godot and platforms

maneki-vfx needs Godot 4.7 or later. CI (`.github/workflows/test.yml`) runs the unit tests and
`tests/scripts_test.sh` with Godot 4.7.2 on Linux, macOS and Windows, and the unit tests on Linux with Godot
4.6.3 and 4.5.2 as probes that do not fail a build. Every Godot download is checked against Godot's own published
SHA-512. The render smoke needs a GPU, so it runs by hand. Each release lists what has passed:

| Release | Unit tests (headless) | Render smoke |
|---|---|---|
| 0.2.0 | Godot 4.7.2 on Linux, macOS and Windows; Godot 4.6.3 and 4.5.2 on Linux | Godot 4.7.2 on macOS (Apple silicon), Forward+ |

A platform or a Godot version joins this table once a run on it has passed. The Compatibility and Mobile
renderers are untested.

## Tags

Each release is a tag, `vX.Y.Z`, and the skill installs the addon by cloning the tag named in
`skills/maneki-vfx/SOURCE`.

- `tools/release.sh` refuses a version that is already tagged.
- A frozen corpus never changes after its tag: CI's `compat` job compares `tests/compat/<version>/` with the tag
  `v<version>`.
- `tools/release.sh` prints a single atomic push that moves `main` and creates the tag together, so `SOURCE`
  never names a tag that is not there yet.

Only the latest release gets fixes.
