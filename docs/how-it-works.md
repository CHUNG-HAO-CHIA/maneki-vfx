# How it works

Three parts: a JSON format for effects, a Godot addon that plays it, and an agent skill that teaches your coding
agent to write it and check its own work.

## The loop

The skill (`skills/maneki-vfx/SKILL.md`) gives the agent one loop:

1. **Plan in words.** Beats with times (anticipation, hit, hold, decay), layers and their roles, a palette, and
   the closest example.
2. **Write** `vfx/<name>.vfx.json`, starting from that example.
3. **Validate.** Errors name the path of the bad value. Polish warnings say what to change (layering, color,
   anatomy, timing, impact, alpha, loops, style).
4. **Render a contact sheet** and open it: frames through the effect, then a strip of consecutive frames at 60 fps.
5. **Critique** the stills against a polish checklist, then the timing on the strip. **Revise**, and go again.

After four rounds the agent writes three variants (timing, shape, palette), shows them side by side, and breeds
from the one you pick.

Some effects need a step before the plan, and the skill sends the agent to the page for it: a named style (read
the style's brief), an effect that follows an animation (bake the motion first), a reference clip (measure its
timing first), weather, or beams, lights and decals.

## The contact sheet

`render.sh` seeks the effect to each frame and draws it on demand, so any frame can be shown exactly. With
`--reference`, the sheet puts a reference clip's frames above the effect's, lined up on the hit. `--frame 0.12
--size 960x540` renders one frame at full size. Godot's movie writer is used only for clips (`movie.sh`).

## The format

An effect has a `space` (2D or 3D), a `duration`, a palette, events (`hit_stop`, `shake`, `cue`) and layers.

- **10 layer types:** `mesh_shell`, `sprite`, `burst` (particles), `trail`, `screen_flash`, `distortion`,
  `beam`, `light`, `screen` and `decal`.
- **19 shader nodes.** A material is a chain of nodes (`noise`, `shape`, `gradient_map`, `flipbook`,
  `depth_fade`...) that the addon compiles into a Godot shader. Godot's shading language is a GLSL dialect; the
  nodes' functions are in `addons/maneki_vfx/runtime/shaders/nodes.gdshaderinc`.
- **11 roles.** Each layer says what it is (`core`, `glow`, `sparks`, `smoke`...). Styles act by role.
- **12 styles**, each with its own rules. Most add some of the 11 passes (outline, halftone, dither,
  pixelate...), and six bring their own kit textures. A style changes edges, timing, color and texture, and
  tells the agent what to build for it.

The catalog, `addons/maneki_vfx/catalog/catalog.json`, is the format. The validator, the runtime's defaults,
the agent's field reference (`skills/maneki-vfx/references/catalog.md`) and a JSON Schema for editors
(`addons/maneki_vfx/catalog/effect.schema.json`) are all read from or generated from it. Anything outside it is
not valid, so every valid spec plays.

## Design choices

- **An effect is a pure function of time,** and of what the game hands it each frame (a bone, a beam's end, the
  camera). Any frame can be shown directly, the previewer scrubs, and two runs with the same seed are identical.
- **Three clocks.** Play time is what the player counts, hit-stop holds included. Effect time leaves the holds
  out, and a layer's `start` and `life` are on it. A layer's own life runs 0 to 1, and its curves are keyed on it.
- **A held effect is still a function of time.** A `sustain` window maps play time to two effect times: the
  time on the written timeline, which goes back to the window's start at each wrap and drives curves and which
  layers show, and an unrolled time that keeps counting, which drives scrolling, flicker, strikes and particle
  clocks. The map depends only on play time and on how many passes the game asked for (`release()`, `loops`,
  `hold`), so `seek(t)` shows any frame of a held effect, and the sheet shows the intro, `preview.loops`
  passes and the outro. A burst born inside the window is drawn as one copy per pass that can still be alive, so
  each pass's particles live on across the wrap. A release takes effect at the end of the pass under way: that
  is the moment the loop was written to match, so nothing pops.
- **Particles are not Godot's particle nodes,** and nothing is simulated. Each particle's birth, direction,
  speed, size and color come from hashing its index and the seed. Its position is a closed formula of its age,
  worked out in the vertex shader: the launch speed under drag and gravity, landing on one flat ground (dying,
  sticking or bouncing), plus sway, orbit, pull and wander. Child bursts are born where a particle lands or dies,
  and a volume can wrap around the camera. Bursts draw as instanced quads.
- **Drag** is the exact solution of dv/dt = g - kv. When k times the age is small, those terms lose their digits
  in 32-bit floats, so they come from their series instead.
- **Landing.** Without drag, the landing time solves a quadratic, in the form that loses no digits. With drag,
  the height curves the same way all along, so Newton's method, started on the side it converges from, takes a
  fixed ten steps.
- **Bounces.** Each bounce keeps `bounce` of the speed into the ground and loses `friction` of the speed along
  it. So the times bounces start form a geometric series, and which bounce a particle is in is a logarithm.
- **A decal is not Godot's `Decal` node,** which cannot run a custom shader. It is a box drawn with its far faces
  and no depth test. For each pixel it reads the frame's depth, rebuilds the point in the scene, moves it into
  the box's space and runs the material there, as Unity's URP decal projector and Unreal's deferred decals do.
  It is unshaded and lands on opaque surfaces only.
- **Glow over a bright background.** Additive layers can only brighten, and the screen clips each channel at 1
  on its own, so over a sky that is already near 1 in every channel any added color turns white, whatever its
  emission; an HDR color clips toward white the same way in any blend. `backing` draws a layer with
  premultiplied alpha: in one pass it darkens what is behind it by its own alpha, then adds its light, which is
  the dark band an artist would paint behind the glow, sized by the layer itself. `keep_hue` divides a color by
  its brightest channel above 1, so it saturates toward its own hue. A screen blend was the other candidate:
  Godot's shaders offer only mix, add, subtract, multiply and premultiplied alpha, and reading the screen
  texture instead sees only opaque geometry, not the effect's own earlier layers. Measurements are in
  `skills/maneki-vfx/references/format.md`, section 10.
- **Flipbooks** clamp the UV to their frame, so a sample never bleeds into the next frame.
- **No importer.** A spec is read and built when it plays; nothing turns it into a scene file. The previewer
  reloads when the file changes, and a debug build reads an edited effect again on its next spawn.
- **Not every number takes a curve.** Fields the catalog types as `number`, `int`, `vec2`, `vec3` or `range`
  are constants.
- **Your own textures, meshes and shader nodes** go in your project's `vfx/assets.json`, not the shared
  catalog. An effect that uses your own shader node is marked Godot-only.
- **Godot first.** An HLSL copy of the node library, for a runtime in another engine, is in `experimental/hlsl/`.
  No such runtime exists, and the HLSL has never been compiled: see [limits](limits.md).
