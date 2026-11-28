---
description: Restyle a maneki-vfx effect (anime, toon, realistic, dark_fantasy, cyberpunk, pixel_art, ink, painterly, flipbook_drawn, hologram, retro_3d, storybook, or a house style)
argument-hint: <spec path> <style name, style file, or a look in words>
---

Use the maneki-vfx skill to restyle an effect: $ARGUMENTS

`scripts/x.sh` below is `${CLAUDE_PLUGIN_ROOT}/skills/maneki-vfx/scripts/x.sh`; run it from the project folder.

1. Read the style's brief: `scripts/validate.sh --style <style>` with no file prints what to build for it, its
   rules, roles and passes. If I described a look instead of naming a style, write a house style in
   `vfx/styles/` first, as the skill's styles reference says.
2. Render the effect as it is, then with the style (`scripts/render.sh <spec> --style <style>`), and validate it
   with the style (`scripts/validate.sh <spec> --style <style>`). Open both sheets and compare them.
3. A style cannot change a shape. If the restyled sheet still looks like the old effect regraded, or the
   validator prints `Style rule (<style>)` warnings, rework the spec for the style: start from the style's own
   examples (`addons/maneki_vfx/examples/styles/<style>/`, for the seven styles that have them), set every layer's `role`, and fix
   what the style exposes (faint parts lost to opacity steps or dithering, small particles lost to the pixel
   grid, glow, short layers skipped by stepped timing, a layer of the hit dropped with its role).
4. When it looks right, set `"style"` in the spec, validate it, and show me both sheet paths with what changed.
   To compare several styles at once: `scripts/gallery.sh vfx --only <name> --styles own,<style>,<another>`.
