# Security

## Reporting a vulnerability

Use GitHub's private reporting: the repository's Security tab, then "Report a vulnerability". Do not open a public
issue. Include the maneki-vfx version, the Godot version, your OS, and the file or steps that show the problem.

We read security reports before other issues and will tell you what we find. Only the latest release gets fixes.

## What maneki-vfx runs

- In a game, the addon reads effect files, style files and `vfx/assets.json`, and builds nodes and shaders from
  them. It makes no network calls.
- On your machine, the skill's scripts run Godot on your project. `install-addon.sh` copies `addons/maneki_vfx`
  into your project, from the copy beside the skill or, when there is none, from a clone of this repository at
  the tag named in `skills/maneki-vfx/SOURCE`. Then the addon's installer enables the plugin and adds the
  `ManekiVfx` autoload in `project.godot`. `read-clip.sh` runs `ffmpeg` and `ffprobe` on the clip you name.
  `read-picture.sh` reads the picture you name and writes under `.maneki-vfx/` and to the style path you give.
  Nothing else uses the network.

## In scope

- An effect or style file that makes the addon run code it does not ship, crash or hang the game, or write files.
- A file name, path or spec that makes a script run another command, or write outside your project or the folder
  you named.
- Anything that makes `install-addon.sh` fetch something other than the pinned tag.

## Out of scope

- Shader nodes you add in your own `vfx/assets.json`: they are your code.
- Bugs in Godot, in your coding agent or in the `skills` CLI. Report those to their makers; Godot's policy is at
  https://github.com/godotengine/godot/security/policy.
- An effect that is slow because it asks for a lot, such as a burst of a million particles. Open a normal issue.
