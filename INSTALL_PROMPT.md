# Installing maneki-vfx

Pick the lines for your agent. Each route gives your agent the maneki-vfx skill. The first time you ask for an
effect in a Godot project, the agent copies the addon into it (`addons/maneki_vfx`), enables it and renders a
test effect. You need Godot 4.7 or later, a display and a GPU, and a POSIX shell (on Windows, Git Bash). To update
later, see [docs/updating.md](docs/updating.md).

## Claude Code: the plugin

Type these in Claude Code:

```text
/plugin marketplace add francosae/maneki-vfx
/plugin install maneki-vfx@maneki-vfx
```

From a shell instead: `claude plugin marketplace add francosae/maneki-vfx`, then
`claude plugin install maneki-vfx@maneki-vfx`.

You get the skill, which Claude uses whenever you ask for an effect, and two commands: `/maneki-vfx:vfx-new` and
`/maneki-vfx:vfx-restyle`. To update later, from a shell: `claude plugin marketplace update maneki-vfx`, then
`claude plugin update maneki-vfx@maneki-vfx`.

## Codex: the plugin

Run these in your own terminal, not inside Codex:

```sh
codex plugin marketplace add francosae/maneki-vfx
codex plugin add maneki-vfx@maneki-vfx
```

Then start a new Codex session. Codex uses the skill whenever you ask for an effect. Codex runs commands in a
sandbox that cannot open windows, so it asks before each render to run Godot outside the sandbox: approve it.
To update later: `codex plugin marketplace upgrade maneki-vfx`, then `codex plugin add maneki-vfx@maneki-vfx`.

## Gemini CLI: the extension

```sh
gemini extensions install https://github.com/francosae/maneki-vfx
```

You get the skill and two commands: `/vfx-new` and `/vfx-restyle`. Gemini asks you to confirm the first time it
uses the skill. To update later: `gemini extensions update maneki-vfx`.

## Cursor, GitHub Copilot, OpenCode and most other agents: the skills CLI

Run this in your Godot project, in your own terminal:

```sh
npx skills add francosae/maneki-vfx
```

Pick your agents when it asks. It puts the skill where each one reads skills (`.agents/skills` for most of them).
Codex reads that folder too, so this also works for Codex in one project. The first time you ask for an effect,
the agent downloads the Godot addon with git, so it needs the network once. If your agent runs commands in a
sandbox, approve that download and each Godot render outside it. To update later: `npx skills update`.

## Any agent: paste this prompt

Paste this into any coding agent opened in a Godot 4 project:

```text
Install maneki-vfx into this Godot project. maneki-vfx lets you author game VFX as JSON effect specs that a
Godot addon plays, and render them to contact sheets you can look at.

If you run commands in a sandbox: the clone in step 1 needs the network, and the self-test in step 4 opens a
window. Ask me to approve those commands outside the sandbox (in Codex, request escalated permissions). Never
search the disk for another copy of maneki-vfx.

1. Clone the repository into a temporary folder outside this project:
   git clone --depth 1 https://github.com/francosae/maneki-vfx <temp>/maneki-vfx
2. Copy the folder <temp>/maneki-vfx/skills/maneki-vfx into the folder you load this project's skills from:
   .claude/skills/maneki-vfx for Claude Code, .agents/skills/maneki-vfx for Codex, Cursor, Gemini CLI, GitHub
   Copilot, OpenCode and most others. If that folder already exists, maneki-vfx is installed: delete the old
   folder first, then copy, so the new skill replaces it instead of landing inside it. If your sandbox will not
   let you write there (Codex keeps .agents read-only), ask me to approve the copy outside the sandbox; never
   put the skill in a folder you do not read.
   If you do not load skills from a folder, use .agents/skills/maneki-vfx, read its SKILL.md now, and follow it
   for every effect task. Below, <skill> is the folder you copied it to.
3. Install the addon (the scripts are POSIX sh):
   <skill>/scripts/install-addon.sh --project <this project> --from <temp>/maneki-vfx
   It copies addons/maneki_vfx into the project, enables the plugin and registers the ManekiVfx autoload.
   Tell me every change it reports to project.godot. If it says addons/maneki_vfx already exists, this is an
   update: show me the two versions, and ask me before you run the same command with --update. It then prints
   the changelog entries between them: show me the Breaking ones. If it ends with a migrate.sh command, show me
   the files it lists and run that command only with my yes.
4. Run the self-test: <skill>/scripts/check.sh --project <this project>
   It needs Godot 4.7 or later and opens a small window for a few seconds. Its last line is the path of a
   contact sheet: open that image, look at it, and show it to me. If it suggests a .gitignore line, add it.
5. If this project will use 2D effects that glow, tell me that this needs HDR 2D, which changes how all 2D art
   in the game blends, and ask me before running install-addon.sh again with --hdr-2d.
6. Matching an effect to a reference video needs ffmpeg and ffprobe; nothing else does. If they are not on
   PATH, tell me, and do not install them unless I ask.
7. Delete <temp>/maneki-vfx. From now on, when I ask for an effect, follow the maneki-vfx skill.
```
