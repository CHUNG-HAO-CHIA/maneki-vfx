# Limits

What maneki-vfx does not do yet, so you know before you hit it.

## Overall

- **Godot only.** No Unity, Unreal or web runtime exists. An HLSL copy of the shader node library sits in
  `experimental/hlsl/`, outside the addon; it has never been compiled, and nothing uses it.
- **Rendering needs a display and a GPU.** The render command opens a small window. Validation and the unit
  tests run headless.
- **Your agent, your machine.** There is no hosted service: your coding agent writes the effect and renders it
  locally.
- **No automatic critic.** The agent judges its own contact sheet against a checklist. Nothing scores a render.

## Cost in a game

- The first spawn of each effect reads, checks and builds it on the main thread: 39 to 98 ms for the examples
  measured, headless. Later spawns of the same path cost about 1 ms. The first frame that draws it compiles its
  shaders: 80 to 330 ms in a window with cold shader caches. `warm_up` pays both on a loading screen
  ([in your game](in-your-game.md#what-an-effect-costs)).
- An effect off screen or hidden skips its per-frame GDScript work, but its particles and meshes still go to the
  GPU, and their vertex shaders run. A visible effect costs about 0.1 ms of main-thread time a frame (more with
  moving beams): see [in your game](in-your-game.md#every-frame).
- `screen_flash` and `screen` layers draw on fixed canvas layers, 100 and 99, over a HUD on a lower layer. They
  cover the whole screen wherever the hit is, on screen or not: hide the player, or lower
  `ManekiVfx.flash_scale`, to keep them off.

## Effects on animated models

- A burst born on an anchor cannot be, or have, a child burst.
- Points baked over a model's surface carry no normal, so nothing launches straight off the skin.
- An effect's anchors without a motion file sit at its origin in the render until a game binds them; the
  validator says so and points to `points`, which is the way to aim an effect.
- Anchor bursts and beams in 2D are untested in a real render. There is no 2D motion baker: the format reads 2D
  positions, but no tool writes them.
- Motion files can hold rotations; nothing reads them yet.

## The format

- Limits that keep any valid effect from stalling a game: at most 128 layers, a particle lives at most 60 s, and
  a one-shot effect (or one pass of a held one) plays at most 120 s, hit-stops included; past each the validator
  says so with an error. A stream draws at most 4,000 particles at once, and a burst child at most 16,000 per
  burst: the validator warns when the rate and lifetime ask for more. A `Budget:` warning flags an effect whose
  bursts draw more than 20,000 particle quads at once (ribbons count each joint), about where one copy can cost a
  frame on its own.

- No dedicated smear or after-image layer.
- A burst collides only with one flat ground. Particles cannot be pinned to the screen. A billboard turns around
  y only.
- No caps on the cylinder mesh. A solid mesh shell does not write depth. `depth_fade` does not work on a burst.
- A light cannot follow particles. A sprite, light or burst cannot follow a trail's head, or a path without
  sampled keys.
- No periodic or pulse node. `shake` has no direction.
- Added light over a bright background clips to white unless its layers set `backing` (and `keep_hue` for
  colors above 1). Nothing adjusts an effect to the scene behind it on its own: the validator warns only when
  `preview.background` is bright, or when five or more beams are stacked.
- A `screen` layer cannot desaturate or color-grade what is under it.
- The kit has no leaf or petal shape.
- A project's own shader node has no way to supply a port for other engines.

## Styles

- A style cannot decide what a hit-stop gets (a hit grammar).
- No low-resolution buffer shared by a whole effect: pixel art snaps to a grid of game pixels on the screen
  instead.
- A style cannot add overshoot.
- One layer cannot opt out of its style's `frame_step` (a role can have its own).

## Not tried

- Drawing on Godot before 4.7, and on Windows and Linux. The unit tests pass on all three systems and on Godot
  4.5 and 4.6, but they do not draw; the render smoke has run on macOS with Godot 4.7.2 only;
  [versioning.md](versioning.md) lists what each release has passed on.
- The Compatibility and Mobile renderers, including the Compatibility renderer's depth path (decals and
  `depth_fade`).
- Real game footage, and clips with a variable frame rate, in the clip reader.

## Left out on purpose

- Turning a reference picture into a tiling texture. A crop bakes in another game's background and copies its
  art.
