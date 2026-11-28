# Updating maneki-vfx

maneki-vfx comes in two parts that update separately: the skill your agent reads, and the addon copied into your
Godot project (`addons/maneki_vfx`). Nothing changes in your project until you run step 2. Commit your project
first.

## 1. Update the skill

| You installed it with | Update with |
|---|---|
| Claude Code's plugin | `claude plugin marketplace update maneki-vfx`, then `claude plugin update maneki-vfx@maneki-vfx` |
| Codex's plugin | `codex plugin marketplace upgrade maneki-vfx`, then `codex plugin add maneki-vfx@maneki-vfx` |
| Gemini CLI's extension | `gemini extensions update maneki-vfx` |
| The skills CLI | `npx skills update` (`npx skills check` says whether there is one) |
| The pasted prompt | Paste [INSTALL_PROMPT.md](../INSTALL_PROMPT.md) again: it replaces the skill folder |

## 2. Update the addon in your project

Ask your agent to run the skill's script, or run it yourself from the project folder:

```sh
<skill>/scripts/install-addon.sh --update
```

It prints your version and the new one, then the changelog entries between them. Read the "Breaking" ones. Then
it moves your old addon to `.maneki-vfx/backup/maneki_vfx-<old version>`, installs the new one, keeps Godot's
`.import` files so the addon's textures keep their UIDs, and checks your own effects, styles and `assets.json`.

## 3. Bring your files up to date

When the check finds old names or changed defaults, the installer prints one command, such as:

```sh
<skill>/scripts/migrate.sh --project . --write --from 0.2.0 .
```

It renames what was renamed and writes the old value of every changed default into the files that relied on it,
so your effects build as they did. It prints each change and leaves everything else in the file as it was. Run
it with `--check` instead of `--write` to see the changes first, or in CI to fail a build that still has old
names.

Run it now. The installer records the release you came from in `addons/maneki_vfx.updated-from`, and until
`migrate.sh --write` has run on the whole project, `validate.sh` and `check.sh` print a notice and `migrate.sh`
takes that release as `--from` when you leave it out. The record goes once the whole project is migrated. A
file you add later that was written for an old release needs `--from <that release>`: without a record,
`migrate.sh --write` refuses to guess when the addon has changed a default.

Then run `<skill>/scripts/check.sh`.

## Stay on a release

- Your project: `install-addon.sh --pin` writes `addons/maneki_vfx.pin`. The skill stops suggesting updates and
  `--update` refuses until `--unpin`. Commit the file so the whole team stays on that release.
- The skill: the skills CLI installs a tag with `npx skills add francosae/maneki-vfx@v0.2.0`. Codex adds a
  marketplace at a tag with `codex plugin marketplace add francosae/maneki-vfx --ref v0.2.0`. For Claude Code and
  Gemini CLI, do not run step 1.

## Go back

```sh
<skill>/scripts/install-addon.sh --from .maneki-vfx/backup/maneki_vfx-0.2.0 --allow-downgrade
```

It puts the backup back (and backs up the addon it replaces), then pins the project to that release. Going back
from any other copy works the same way: `--from` takes a repository or an addon folder. Without
`--allow-downgrade`, the installer refuses to replace an addon with an older one.

## Files the installer leaves in your project

- `.maneki-vfx/`: renders, and the backups above. Add `.maneki-vfx/` to `.gitignore`.
- `project.godot.maneki-vfx.bak`: `project.godot` as it was before the installer last changed it. Add it to
  `.gitignore`, or delete it once the project opens.
- `addons/maneki_vfx/CHANGELOG.md`: the changelog of the release you have.
- `addons/maneki_vfx.pin`, if you pinned the project.
- `addons/maneki_vfx.updated-from`, after an update, until `migrate.sh --write` has run on the whole project.
  Commit it with the update, so a teammate's `validate.sh` says the files still need migrating.

[versioning.md](versioning.md) says what each kind of release may change.
