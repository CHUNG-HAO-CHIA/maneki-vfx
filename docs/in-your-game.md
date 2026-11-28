# Playing effects in your game

The installer enables the addon and registers the `ManekiVfx` autoload. Every function is also static, so you can
preload the script instead:

```gdscript
const Vfx = preload("res://addons/maneki_vfx/maneki_vfx.gd")

func _on_sword_hit(at: Vector3) -> void:
	var fx: Vfx.Player3D = Vfx.spawn("res://vfx/sword_hit.vfx.json", get_tree().current_scene, at)
	if fx == null:
		return
	fx.hit_stop.connect(_freeze_gameplay)
	fx.shake.connect(_shake_camera)
	fx.cue.connect(_on_vfx_cue)
```

`spawn` returns null when the effect does not load, and the reasons are in Godot's output.

**Flashes and shake: give players a setting.** Full-screen flashes can trigger seizures in people with
photosensitive epilepsy, and a game that spawns many hits a second can strobe the screen. Platform guidelines
ask for a way to reduce flashing and camera shake. Two settings on the autoload apply to every effect, on top
of its style:

```gdscript
ManekiVfx.flash_scale = 0.0
ManekiVfx.shake_scale = 0.5
```

`flash_scale` 0 turns screen flashes off, 0.3 tones them down, and 1 draws them as written. `shake_scale` scales
the shake signal's amplitude and the camera offset `drive_camera` applies. Bind them to your options menu. `flash_scale` never raises a flash above what the effect wrote. It scales
`screen_flash` layers, not `screen` layers (rain, speed lines, a pulse), which do not flash. Typing the player as
`Vfx.Player3D` (or `Vfx.Player2D`) gives you completion in the editor.

## The API

`ManekiVfx`:

- `VERSION`: the addon's version, such as `"0.2.0"`.
- `spawn(path: String, parent: Node, at = null, options := {}) -> Node` builds the effect under `parent`, places
  it at `at`, plays it once and frees it when it ends. A looping effect is not freed: call `queue_free()` on it.
  An effect with a sustain window is held until you call `release()` on it, then plays its outro and frees
  itself.
- `create(path: String, options := {}) -> Node` returns the player without adding it to the tree or playing it.
  It is yours to add or to `free()`.
- `check(path: String, options := {}) -> Dictionary` reads and checks an effect into the cache and returns
  `{ok, errors, warnings, godot_only, spec}`. It builds no node, so it is the call for checking every effect at
  boot or in an export check. `spec` is the cache's own copy, which every player of that effect shares: read it,
  do not change it.
- `load_effect(path: String, options := {}) -> Dictionary` returns `{ok, errors, warnings, godot_only, player,
  spec}`. `player` is null when `ok` is false. The player is yours, as with `create`: add it to the tree (it then
  goes when its parent goes) or call `free()` on it. A player that is never added or freed stays in memory.
- `warm_up(path: String, parent: Node, options := {}) -> bool` pays an effect's first-spawn costs on a loading
  screen. It reads and checks the effect into the cache, then draws one copy for one frame in a small viewport of
  its own under `parent`, so the renderer compiles its shaders then. It returns false if the effect does not
  load. `parent` must be in the scene tree.
- `apply_glow(env: Environment, player: Node) -> void` writes the effect's glow settings into an Environment.
- `flash_scale: float` (0 to 1, default 1) scales every screen flash; `shake_scale: float` (default 1) scales
  every shake signal and the camera offset `drive_camera` applies. They hold for every effect, on top of its
  style.
- `clear_cache(path: String = "") -> void` drops one effect from the spawn cache (under every style), or every
  effect when `path` is empty. Players already in the scene keep what they use.

`at` is a `Vector3` or `Transform3D` in 3D, a `Vector2` or `Transform2D` in 2D. Any other type prints a warning,
and the effect plays at the parent's origin. A null `parent` is an error, and `spawn` returns null.

`options` may hold:

- `style`: another style for this effect.
- `seed`: the particle seed. Left out, each spawn gets its own, so two torches side by side do not flicker in step.
- `cache: false`: read the files again instead of using the cache.
- `loops`: for an effect with a sustain window, play the loop this many times, then the outro. No code needed.
- `hold`: for an effect with a sustain window, seconds after the start at which it is released for you.

A player, from `spawn` or `create`:

- `play(from: float = 0.0)` plays from `from` seconds.
- `stop()` stops where it is.
- `seek(t: float)` shows time `t`.
- `is_playing() -> bool`.
- `time() -> float` is the current time.
- `duration() -> float` is the full length, hit-stop holds included.
- `spec() -> Dictionary` is the checked effect. Copies of one effect share it: read it, do not change it.
- `bind_skeleton(skeleton: Node)` makes the effect follow the skeleton's live bones instead of its baked motion.
- `bind_anchor(anchor_name: String, node: Node, offset = null)` makes one anchor of an effect that rides an
  animated model follow a node. To aim an effect at things in the game, use its points (`set_point`,
  `bind_point`), which the render can show.
- `unbind()` goes back to the baked motion.
- `set_point(point_name: String, at)` moves one of the effect's `points` (a `Vector3` in 3D, a `Vector2` in 2D,
  in world space), and with it every layer on that point: beam ends, layers that follow it, layers that span
  it. `null` hands it back to the spec.
- `bind_point(point_name: String, node: Node, offset = null)` makes a point follow a node every frame, offset
  in the node's own space. A null node hands it back to the spec. If the node is freed, the point stays where
  the node last was.
- `set_point(layer_id: String, end: String, at)` moves the `"from"` or `"to"` end of one beam alone, and wins over
  the point that end names. `null` hands it back. A layer id that is not a beam, or an end other than `"from"`
  and `"to"`, prints a warning and changes nothing.
- `release()` ends the hold of an effect with a sustain window: it finishes the pass of the loop it is in, then
  plays the outro and ends (and frees itself if it was spawned). The outro starts at the end of the pass rather
  than at once because the end of the loop is the one moment where everything on screen matches the start of
  the outro, so nothing pops; the wait is at most the loop's length, which the effect's author keeps short where
  a fast answer matters: under half a second for `energy/held_beam_3d`, 4 s for `environment/campfire_3d`,
  whose slow flicker needs a long loop, plus its 1.2 s outro.
- `set_loops(count: int)` plans a sustained effect to play its loop `count` times in all, then the outro. 0 or
  less holds it again.
- `hold_for(seconds: float)` plans the release for that play time. A `set_loops` or `hold_for` that falls before
  the pass under way ends the hold at the end of that pass, as `release()` does. Once the outro has begun, the
  plan stays.
- `is_held() -> bool` is true while a sustained effect has no planned end.
- `speed: float` is the playback rate. 0.25 is quarter speed.
- `autofree: bool` frees the player when it ends. `spawn` turns it on for an effect that does not loop.
- `drive_camera: bool` lets the player shake the current camera itself.
- `cull: bool` (default true) skips the per-frame work of an effect that is off screen (below). Its clock, events
  and `finished` still run.
- The signals `finished`, `hit_stop(duration: float)`, `shake(amplitude: float, duration: float)`,
  `cue(cue_name: String)`, and for a sustained effect `sustain_started` (the effect reached its loop: the beam
  is fully on) and `released` (the outro begins).

## What an effect costs

Effects are cached by path. The first `spawn` of an effect reads its file, checks it, loads its style and builds
its shaders. A second `spawn` of the same path only builds nodes. In a debug build, an edited effect, style or
asset is read again on its next spawn. In a release export, files inside the pack are read once.

Measured with Godot 4.7.2 on Apple silicon, headless (so without the GPU's share), as the median of three rounds
of 30 spawns after the first:

| Effect | Layers | Each later `spawn()` |
|---|---|---|
| `environment/rain_3d` | 4 | 0.55 ms |
| `styles/pixel_art/impact` | 6 | 0.88 ms |
| `slash_3d` | 7 | 0.47 ms |
| `hit_spark_2d` | 11 | 0.59 ms |
| `combat/explosion_3d` | 15 | 0.80 ms |

Before the cache, each of those cost 5.1 to 11.8 ms. The first spawn of an effect still costs 39 to 98 ms
headless. In a window with cold shader caches, the first frame that draws it took 80 to 330 ms, because the
renderer compiles its shaders then. A frame at 60 fps is 16.7 ms.

The cache keeps each effect it has spawned (its checked spec, shaders, textures and meshes) until you clear it.
When a level that used a set of effects unloads, and the next level does not use them, call
`Vfx.clear_cache(path)` for each, or `Vfx.clear_cache()` for all, so their memory can go; an effect you clear
pays its first-spawn cost again the next time.

Call `warm_up` on a loading screen to pay that early. After it, the first spawn cost 0.64 to 1.08 ms and its
first frame 7 to 24 ms.

```gdscript
func _ready() -> void:
	for path in ["res://vfx/hit_spark.vfx.json", "res://vfx/explosion.vfx.json"]:
		Vfx.warm_up(path, self)
```

### Every frame

A live effect also costs main-thread time every frame: GDScript works out each layer's curves, places it and
updates its material. Measured headless on Apple silicon, 100 live copies at once, per copy and per frame:

| Effect | Layers | Visible | Hidden or off screen |
|---|---|---|---|
| `impact_3d` | 16 | about 0.1 ms | about 0.03 ms |
| `environment/torch_3d` | 9 | about 0.1 ms | about 0.01 ms |
| `energy/laser_3d` | 21, four of them beams | 0.5 to 0.7 ms | about 0.03 ms |

So a budget of 2 ms of a 16.7 ms frame holds about 20 hits like `impact_3d` on screen at once, or three or four
lasers; a beam costs most while its width or ends move, because its mesh is rebuilt then. The numbers were
taken on a busy machine and vary by a factor of two from run to run.

An effect skips that work while nobody can see it, and keeps its clock running so its events fire and it ends
and frees on time. In the frame it is seen again it shows exactly the frame it would have shown, also when the
camera, the effect or its visibility changed later in that frame, and also when it has stopped. It skips:

- while it is hidden (`visible` false on the player or an ancestor);
- in 3D while a sphere around it is outside the current camera's view, and in 2D while it is that far outside the
  viewport. An effect in a `CanvasLayer`, such as a HUD, is placed where that layer draws it, whatever the world
  camera does. The sphere holds everything the effect draws: twice `preview.extent`, its meshes, sprites, trails
  and beams, how far its particles can fly and how big they get, its lights' range, and its `points` and beam
  ends wherever the game moved them. An effect that rides an animated model (`motion`, `anchors`) or fills the
  view (a camera volume) is never skipped.

An effect built off screen sets up every layer before it skips any, so a light never shines at Godot's default
color and range. Screen flashes (a `dim` too) and screen layers still update while their effect is off screen,
since they cover the screen. The test uses the camera of the effect's own viewport: when a second viewport
shows the same world (split screen), or the sphere cannot know an effect's reach, set `fx.cull = false` on it.
Skipping only saves main-thread time: the GPU still draws an off-screen effect's particles.

For an effect that plays many times a second, `create` it once, add it to the tree, `seek(duration())` so it
shows nothing until the first hit, and call `play()` for each hit: a replay takes under 0.1 ms. One player shows
one copy at a time, so for hits that overlap, build a few and take turns.

## Hit-stop and shake

- The effect holds its own frame during a hit-stop. Freeze your gameplay for the same time in your handler, but
  not with `Engine.time_scale`: that freezes the effect too, which then holds a second time.
- Shake is only a signal: your camera code applies it. Set `fx.drive_camera = true` to let the player move the
  current camera itself.

## Effects the game holds

An effect with a `sustain` window has an intro, a loop and an outro: a beam held while a button is down, a
crater that burns until the fight moves on, a campfire that is lit and put out.

```gdscript
var beam: Vfx.Player3D

func _on_fire_pressed() -> void:
	beam = Vfx.spawn("res://vfx/held_beam.vfx.json", self)
	beam.bind_point("from", hand)
	beam.bind_point("to", target)
	beam.sustain_started.connect(_start_damage)
	beam.cue.connect(func(n): if n == "tick": _deal_damage())

func _on_fire_released() -> void:
	beam.release()
```

For the simple cases, the spawn options plan the hold: `{"loops": 3}` plays the loop three times,
`{"hold": 2.0}` releases it 2 s after the start. Each pass of the loop fires the events inside it again, so a
`cue` there is a per-tick hook.

The clocks of a held effect:

- `time()` is play time since `play()`, counting every pass and every hit-stop.
- `duration()` is the full play length for the current plan: `INF` while the effect is held with no planned
  end, finite once `release()`, `set_loops` or `hold_for` gave it one.
- `seek(t)` shows play time `t` under the current plan, so it stays a pure function of time and of what the
  game handed it: two players with the same plan show the same frame at the same `t`.

## Beams, and effects that follow a character

- A beam built from several layers names its ends in the spec's `points`. Aim it, or stop it at a wall, by moving
  a point: `fx.set_point("to", hit_position)`, each frame if the target moves. Everything on that point moves
  with it: every beam's end, the impact that follows it, the dust that spans the beam. To run it from a hand to
  a target:

  ```gdscript
  fx.bind_point("from", hand)
  fx.bind_point("to", enemy)
  ```

  An end named after an anchor in the spec follows that anchor by itself.
- An effect with a `motion` (a weapon trail baked from an attack clip) starts when the clip reaches
  `motion.offset`, placed at the model's root. It plays the baked motion. `fx.bind_skeleton(skeleton)` or
  `fx.bind_anchor(name, node)` reads the live bones instead. Pause the character's animation during a hit-stop.

## Glow and draw order

- Call `Vfx.apply_glow(environment, fx)` once to write the effect's glow settings into your WorldEnvironment's
  Environment. In 2D, that Environment's background mode must be Canvas, and the project needs HDR 2D
  (`rendering/viewport/hdr_2d`). HDR 2D changes how every 2D sprite blends, so turn it on deliberately:
  `install-addon.sh --hdr-2d`.
- In 3D each layer draws at a render priority equal to its place in the effect's list, across the whole scene. A
  later layer draws over your own see-through materials (priority 0 by default) and over other effects' earlier
  layers, whatever their distance from the camera.
- `screen_flash` and `screen` layers are hidden while their player is hidden (`visible` false on it or on an
  ancestor), like the effect's other layers.
- `screen_flash` layers draw on canvas layer 100 (except in `dim` mode) and `screen` layers on canvas layer 99, in
  2D and in 3D, so they cover anything on a lower canvas layer, a HUD included. Put a HUD that must stay on top on
  layer 101 or higher. The two numbers cannot be changed yet.

## Keeping the tools out of your game

The runtime needs only part of `addons/maneki_vfx/`. A default export also packs the tools, the example effects and
the JSON Schema, about 1.4 MB of files the game never reads. To leave them out, add this line to the export preset's "Filters to exclude
files/folders from project" (Project > Export, the Resources tab):

```text
addons/maneki_vfx/tools/*, addons/maneki_vfx/examples/*, addons/maneki_vfx/catalog/effect.schema.json
```

The game still needs `catalog/catalog.json`, `runtime/`, `styles/` and `textures/`. If you play an example
directly, copy it into your own `vfx/` folder first. The examples name the addon's textures by `res://` path or
kit name, so a copy works from any folder.

The agent's version of this page, with the full reference behind it, is section 4 of
[SKILL.md](../skills/maneki-vfx/SKILL.md).
