---
description: Make a new game VFX effect with maneki-vfx from a description
argument-hint: <the effect in plain words, e.g. "toon sword slash in blue, 3D, using my streak texture">
---

Use the maneki-vfx skill to make this effect in the current Godot project: $ARGUMENTS

The skill's scripts are in `${CLAUDE_PLUGIN_ROOT}/skills/maneki-vfx/scripts/`; run them from the project folder.
Follow the skill's loop exactly. If `addons/maneki_vfx` is missing from the project, do the skill's first-run
steps: `"${CLAUDE_PLUGIN_ROOT}/skills/maneki-vfx/scripts/install-addon.sh"`, then `check.sh`, and show me its
sheet. Before you plan, check the skill's decision points: a named look (read the style's brief), an effect that
follows an animation (bake the motion first), a reference clip or picture (read the clip first), weather or
ambience, or a beam, light, decal or full-screen layer; read the page each one names. Plan the beats, layers
(each with its role) and palette in words first, write `vfx/<name>.vfx.json` from the closest example with a
`role` on every layer, validate it, render it, open and look at the contact sheet, critique it against the polish
checklist with a separate timing pass on the motion strip, and revise. After 4 rounds, show me three variants to
pick from and breed from my pick.
