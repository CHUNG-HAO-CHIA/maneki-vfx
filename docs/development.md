# Working on maneki-vfx

## Layout

```text
project.godot                  the development project: the addon runs in place here
addons/maneki_vfx/             the Godot addon; a game gets only this folder
  catalog/catalog.json         the format: every layer, node, field, type and default
  catalog/effect.schema.json   a JSON Schema generated from the catalog, for editors
  maneki_vfx.gd                the game API: spawn, create, load_effect, warm_up, apply_glow
  runtime/                     the validator, the effect cache, players, layers, particles, styles, the
                               shader compiler and its node library
  tools/                       render, preview, validate, install, gallery, the clip reader, the motion
                               baker and rig reader, the style tools
  examples/                    the example effects, by kind
  styles/                      the twelve built-in styles; styles/kit/ holds their textures
  textures/flipbooks/          a looping flame and a smoke puff
  plugin.cfg, plugin.gd        the editor plugin: the ManekiVfx autoload and the preview menu item
  LICENSE                      a copy of the repository's license, so it travels with the addon
skills/maneki-vfx/             the agent skill: SKILL.md, references/, scripts/
.claude-plugin/                the Claude Code plugin and its marketplace entry
commands/                      /vfx-new and /vfx-restyle: a .md for Claude Code, a .toml for Gemini CLI
gemini-extension.json          the Gemini CLI extension
tools/gen_agents.gd            writes gemini-extension.json and commands/*.toml from the Claude Code files
tools/compat_corpus.gd         freezes a release's compatibility corpus in tests/compat/<version>/
tools/release.sh               prepares a release (maintainers only); tools/release_records.gd lists its changes
experimental/hlsl/             an HLSL copy of the node library, never compiled; not part of the addon
tests/                         the tests and their fixtures; tests/compat/ holds the frozen corpus of each release
docs/                          these pages
.github/                       CI, the bug form and the pull request template
INSTALL_PROMPT.md              the copy-paste install prompt
```

## Tests

[tests/README.md](../tests/README.md) lists every check. Run the unit tests on every change. They need no GPU:

```sh
godot --headless --path . --script res://tests/run_tests.gd
```

Run the render smoke when a change can alter what an effect draws. It renders every spec and needs a display and
a GPU:

```sh
tests/render_smoke.sh
```

Run the scripts' test when you change a script in `skills/maneki-vfx/scripts/`. It installs, updates, migrates,
downgrades and pins a scratch project, headless:

```sh
tests/scripts_test.sh
```

CI (`.github/workflows/test.yml`) runs on every pull request and every push to `main`: the unit tests with Godot
4.7.2 on Linux, macOS and Windows (and on Linux with 4.6.3 and 4.5.2 as probes that may fail), the scripts' parse
check and `tests/scripts_test.sh` on all three, and a `compat` job that checks the examples use current names,
that each tagged corpus is unchanged since its tag, and that each corpus migrates and validates through the
scripts. On `main` and on pull requests to it, the `compat` job also fails when the addon, the skill or the
plugin differ from the newest release tag while `VERSION` still names it. The render smoke needs a GPU, so it
runs by hand.

## The compatibility corpus

`tests/compat/<version>/` holds what a release could read: every example, fixture, built-in style and
`assets.json`, the files they use, and generated files that use each catalog entry nothing else does. Beside them
are the catalog as released, an index of every file with its SHA-256, and `look.json`, what a set of them builds
as numbers (every layer type, flash mode, event and feature appears in that set, and each built-in style is
applied to `tests/fixtures/style_probe_3d` and `style_probe_2d`). `tests/unit/compat_corpus.gd` makes every
later release load, validate and build all of them, directly or through migration, and build the same numbers.

The rule: **files under `tests/compat/<version>/` are never edited once that version is tagged.** The test fails
when a file differs from its recorded SHA-256, and CI compares the folder with its tag. `tools/release.sh` freezes
the corpus of the version it releases. Before a version is tagged, refreeze it after a change to the catalog, the
examples or the fixtures:

```sh
godot --headless --path . --script res://tools/compat_corpus.gd -- 0.2.0
```

It refuses a version that is tagged. It fails, naming the entry, when nothing in the corpus uses a catalog entry
and it cannot generate a file that does: add an example or a fixture that uses it.

When a change is meant to alter what an old file builds, declare it in `tests/compat/look-changes.json`
(`{"corpus": "0.2.0", "file": "<its key in look.json>", "since": "<the release>", "why": "..."}`) and name the
effect in that release's changelog.

## Changing the format

Add fields, options and kinds freely. To rename or remove one, or to change a default, record it in the catalog's
`compat` section, or the corpus test fails:

- a rename or removal in `compat.renames`: `{"in": "layers.burst", "old": "drag", "new": "damping", "since":
  "0.3.0"}`. `in` is the group of fields (or, for a kind's own name, the list of kinds: `layers`, `nodes`,
  `events`, `meshes`, `paths`, `passes`); add `"field"` for an enum option; leave out `"new"` and add `"note"`
  for a removal. The old name then works, with a warning, until the next minor release. A removed layer type,
  node, event or pass is left out of an old file, with the note; a removed mesh shape or path type is an error
  with the note. To rename a name again, keep its first record and add one from the middle name
  (`{"old": "damping", "new": "slowdown"}` after `{"old": "drag", "new": "damping"}`): a file with either old
  name goes straight to the newest, and `migrate.sh` makes the change in one run.
- a changed default in `compat.defaults`: `{"in": "events.hit_stop", "field": "duration", "was": 0.06,
  "since": "0.3.0"}`.
- a new format: append it to `compat.formats` with the renames that turn a file of the previous format into one
  of the new, and set the catalog's `format` and `FORMAT` in `runtime/spec.gd` to it.

Then run `skills/maneki-vfx/scripts/migrate.sh --project . --write --from <the release you are making>
addons/maneki_vfx/examples tests/fixtures` so the shipped files use the new names (`--from` the previous release
instead writes the old defaults into them), and name each change in the changelog. Renames and changed defaults
wait for a minor release.

After any catalog edit, regenerate the agent's field reference and the JSON Schema:

```sh
godot --headless --path . --script res://addons/maneki_vfx/tools/gen_reference.gd
```

Never edit `skills/maneki-vfx/references/catalog.md` or `effect.schema.json` by hand. The unit tests fail when
either is out of date.

## Other agents' files

Claude Code's files are the source: `.claude-plugin/plugin.json` and `commands/*.md`. After you change one, write
the Gemini CLI files from them:

```sh
godot --headless --path . --script res://tools/gen_agents.gd
```

`tests/unit/agents.gd` fails when `gemini-extension.json` or a `commands/*.toml` is out of date.

## Files Godot makes

Commit the `.uid` file that Godot writes beside each script and shader. It holds the file's UID, and Godot asks
for these files to be committed (since 4.4) so that a UID stays the same in every clone. For the addon that also
means every install and every update gives a script the same UID, so a user's scenes that reference it keep
working. `godot --headless --path . --import` writes the `.uid` files for new scripts without opening the editor.
`.godot/` and `.import` files are not committed.

## The version

One version, kept in six places: `addons/maneki_vfx/plugin.cfg`, `VERSION` in `addons/maneki_vfx/maneki_vfx.gd`,
`.claude-plugin/plugin.json`, line 2 of `skills/maneki-vfx/SOURCE` (with a `v`), the version shown in
`docs/index.html`, and the newest release in `CHANGELOG.md`. `gemini-extension.json` takes its version from
`plugin.json` through `tools/gen_agents.gd`. `tests/unit/package.gd` fails when any of them differs from
`VERSION`, and `tests/unit/agents.gd` when `gemini-extension.json` does. `tools/release.sh` sets them all.
[versioning.md](versioning.md) says what each kind of release may change.

## Releasing

`main` is what the plugin and the skills CLI install, so it holds only released code: the addon, the skill, the
plugin and the commands on `main` are always those of the latest release. Work collects on a branch,
`release/X.Y.Z`. Docs and CI fixes may go to `main` between releases.

1. On the release branch, merge `main` in. In `CHANGELOG.md`, turn Unreleased into `## [X.Y.Z] - YYYY-MM-DD`.
   Anything under Breaking makes it a minor release, not a patch; a minor release with nothing to list says "No
   breaking changes." Commit.
2. Run `tools/release.sh X.Y.Z`. It refuses a dirty tree, checks the changelog section against the kind of
   release and the changes the catalog records, sets the version everywhere, freezes `tests/compat/X.Y.Z/`, runs
   the unit tests, `tests/scripts_test.sh`, the generators' checks and `claude plugin validate`, and puts the tree
   back if any of them fails.
3. By hand: `tests/render_smoke.sh` (every spec ok; open the sheets of everything the changelog names). In an
   empty Godot project, run `skills/maneki-vfx/scripts/install-addon.sh --project <it> --from .`, then
   `skills/maneki-vfx/scripts/check.sh --project <it>`: every check passes. Update a project made with the
   previous release with `install-addon.sh --update --from .` and read what it prints. Export the project once
   and play an effect in the export. Add the release to the table of tested platforms in
   [versioning.md](versioning.md) once its CI run has passed.
4. Run the commands `tools/release.sh` printed: commit, tag, and one `git push --atomic` that moves `main` and
   creates the tag together. `skills/maneki-vfx/SOURCE` names the tag, so `main` must never reach GitHub before
   its tag does; the atomic push makes that hold.
5. Publish a GitHub release from the tag, with the changelog section as its notes (`tools/release.sh` printed
   the `gh release create` line).
6. On a clean machine: install the skill with `npx skills add francosae/maneki-vfx` and run its
   `scripts/install-addon.sh` in an empty project, which must clone the new tag. Then
   `claude plugin marketplace update maneki-vfx` and `claude plugin update maneki-vfx@maneki-vfx` must move an
   installed plugin to the new version.

A tag never moves and is never deleted once public: installs clone it by name. `tools/release.sh` refuses a
tagged version, and CI checks that a tagged corpus has not changed. When the repository is public, GitHub's
immutable releases setting also makes a published release's tag permanent; turn it on in the repository's
settings. A broken release is fixed by the next patch release.
