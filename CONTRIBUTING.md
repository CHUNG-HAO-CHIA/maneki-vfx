# Contributing

Pluh Inc. maintains maneki-vfx with a small team. Small, focused changes are the easiest to review.

## What fits

- Bug reports. Use the bug form: it asks for the Godot version, the spec and the validator's output.
- Fixes, docs and examples. Send the pull request.
- A new field, node, layer type or style, or any other change to the format: open an issue first and wait for a
  yes. A field is hard to take back once people's effects use it.

## Setup

You need Godot 4.7 or later. The folder with `project.godot` is the development project, and the addon runs in
place there. ffmpeg on your PATH lets the clip reader's tests run in full; without it they print `skip`.

The unit tests take about a minute and need no GPU. CI runs them on every pull request:

```sh
godot --headless --path . --script res://tests/run_tests.gd
```

The render smoke renders every spec and needs a display and a GPU. Run it when a change can alter what an effect
draws, and attach sheets from before and after:

```sh
tests/render_smoke.sh
```

## Rules

- The catalog is the format. To change a field, edit `addons/maneki_vfx/catalog/catalog.json` and regenerate the
  files made from it ([docs/development.md](docs/development.md)). Never edit those by hand. A rename, a removal
  or a changed default also gets a record in the catalog's `compat` section; the compatibility corpus test fails
  without one.
- Never edit a file under `tests/compat/<version>/` once that version is tagged.
- A change in behavior comes with a test in `tests/unit/`.
- A change a user can see gets a line under Unreleased in [CHANGELOG.md](CHANGELOG.md). If a valid effect stops
  validating or looks different, or the game API changes, put it under Breaking with the edit to make
  ([docs/versioning.md](docs/versioning.md)).
- Typed GDScript, following Godot's
  [style guide](https://docs.godotengine.org/en/stable/tutorials/scripting/gdscript/gdscript_styleguide.html), new
  lines under 100 characters, American spelling. No `class_name` in the addon: it would add a global name to every
  user's project.
- The scripts in `skills/maneki-vfx/scripts/` are POSIX `sh`; `dash -n` must pass on each, and
  `tests/scripts_test.sh` must pass after a change to one.
- Commit the `.uid` file Godot makes beside a new script or shader.
- Leave the version alone; a release sets it.

## What happens next

We read issues and pull requests as time allows, with no promised response time. We may ask for changes, or decline
a feature that would grow the format faster than we can maintain it. `main` holds only released code, because the
plugin installs from it, so an accepted change to the addon, the skill or the plugin is merged with the next
release.

By contributing, you agree that your contribution is licensed under the MIT license in [LICENSE](LICENSE).
