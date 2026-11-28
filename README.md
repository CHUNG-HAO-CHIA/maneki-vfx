<p align="center">
  <img src="docs/media/hero.webp" width="100%" alt="A meteor strike, a charged energy beam, a ground slam with a line of fire, and a lightning strike, each a maneki-vfx effect playing in Godot">
</p>

<h1 align="center">maneki-vfx</h1>

<p align="center">
  Game VFX for Godot 4, written as JSON that compiles to GLSL. Describe an effect and your coding agent builds it.
</p>

<p align="center">
  2D and 3D · 63 example effects · 12 styles · MIT · from the makers of <a href="https://maneki.gg">Maneki</a>
</p>

<p align="center">
  <a href="https://francosae.github.io/maneki-vfx/"><b>Copy the install prompt</b></a> · <a href="https://github.com/francosae/maneki-vfx/stargazers">Star it on GitHub</a>
</p>

## Install

**Claude Code**

```text
/plugin marketplace add francosae/maneki-vfx
/plugin install maneki-vfx@maneki-vfx
```

**Other agents**

- **Codex**, in your terminal: `codex plugin marketplace add francosae/maneki-vfx`, then
  `codex plugin add maneki-vfx@maneki-vfx`. Approve when Codex asks to run Godot outside its sandbox.
- **Gemini CLI:** `gemini extensions install https://github.com/francosae/maneki-vfx`
- **Cursor, GitHub Copilot, OpenCode and most others**, in your project: `npx skills add francosae/maneki-vfx`
- **Any agent:** paste the prompt in [INSTALL_PROMPT.md](INSTALL_PROMPT.md), which also has each agent's notes.

The first time you ask for an effect, the agent installs the Godot addon into your project and renders a test
effect. You need Godot 4.7 or later, a display and a GPU, and a POSIX shell (on Windows, Git Bash).

Then ask for an effect in plain words, or in Claude Code:

```text
/maneki-vfx:vfx-new toon sword slash in blue, 3D
```

## Gallery

Each clip is one effect, made from the prompt under it, playing in a Godot test scene. Some last half a second,
some build, hold and release over several.

<table>
  <tr>
    <td width="33%"><img src="docs/media/fx-lightning.webp" width="100%" alt="A lightning bolt strikes the grass and leaves a scorch"><br><sub>"a lightning strike that scorches the grass"</sub></td>
    <td width="33%"><img src="docs/media/fx-summon.webp" width="100%" alt="A rune circle draws itself, then fires a pillar of light"><br><sub>"a summoning circle that draws itself on the ground, then fires a pillar of light"</sub></td>
    <td width="33%"><img src="docs/media/fx-fissure.webp" width="100%" alt="A ground slam sends a line of fire through the ground that erupts at the far end"><br><sub>"a heavy ground slam: a shockwave on impact, then a line of fire cracks through the ground away from the hit and erupts at the far end"</sub></td>
  </tr>
  <tr>
    <td width="33%"><img src="docs/media/fx-ice.webp" width="100%" alt="Ice shards burst out of the ground"><br><sub>"an ice spell: shards burst up out of the ground"</sub></td>
    <td width="33%"><img src="docs/media/fx-portal.webp" width="100%" alt="A swirling purple portal"><br><sub>"a swirling purple portal"</sub></td>
    <td width="33%"><img src="docs/media/fx-campfire.webp" width="100%" alt="A campfire with smoke and embers at night"><br><sub>"a campfire with smoke and embers for my camp at night"</sub></td>
  </tr>
  <tr>
    <td width="33%"><img src="docs/media/fx-rain.webp" width="100%" alt="Heavy rain splashing on the ground"><br><sub>"heavy rain with splashes on the ground"</sub></td>
    <td width="33%"><img src="docs/media/fx-beam.webp" width="100%" alt="Energy gathers into a ball, then a beam fires across the field"><br><sub>"a charged energy wave: energy gathers into a ball for a second, then a huge beam fires across the screen and keeps pushing for two seconds before it dies out"</sub></td>
    <td width="33%"><img src="docs/media/fx-meteor.webp" width="100%" alt="A meteor falls, hits the field and leaves a burning crater"><br><sub>"a meteor falls out of the sky, slams into the field and leaves a burning crater"</sub></td>
  </tr>
</table>

## It follows your model

Effects lock to points on an animated character: a bone, a pair of bones, or points spread over the body.

<table>
  <tr>
    <td width="50%"><img src="docs/media/follow-fists.webp" width="100%" alt="A fighter punches; flames stay on both fists and trail through the punch"><br><sub>"make her fists burn: flames that stay on both hands and trail through the punch"</sub></td>
    <td width="50%"><img src="docs/media/follow-aura.webp" width="100%" alt="A red aura stays on a fighter's whole body while she punches and kicks"><br><sub>"when she powers up, a red aura should rise off her whole body and follow her as she moves"</sub></td>
  </tr>
</table>

## It matches your game

Give it a screenshot and ask for an effect in that look.

<table>
  <tr>
    <td width="50%"><img src="docs/media/match-game.jpg" width="100%" alt="A screenshot of a pixel-art forest game with small blue spirits and pink and orange flowers"><br><sub>The screenshot</sub></td>
    <td width="50%"><img src="docs/media/match-bloom.webp" width="100%" alt="Outlined pink and orange pixel flowers push up in a ring, hold, and sink back"><br><sub>"same look: a healing bloom that grows out of the ground around the spirit, holds for a couple of seconds, then fades"</sub></td>
  </tr>
</table>

## Twelve styles

A style changes edges, timing, color and texture by each layer's role. Set `"style": "ink"` in a spec, or ask for
a restyle. Here the test scene is dressed to match each style; the style itself restyles the effect.

<table>
  <tr>
    <td width="25%"><img src="docs/media/style-anime.webp" width="100%" alt="anime"><br><sub>anime</sub></td>
    <td width="25%"><img src="docs/media/style-toon.webp" width="100%" alt="toon"><br><sub>toon</sub></td>
    <td width="25%"><img src="docs/media/style-realistic.webp" width="100%" alt="realistic"><br><sub>realistic</sub></td>
    <td width="25%"><img src="docs/media/style-dark_fantasy.webp" width="100%" alt="dark fantasy"><br><sub>dark_fantasy</sub></td>
  </tr>
  <tr>
    <td width="25%"><img src="docs/media/style-cyberpunk.webp" width="100%" alt="cyberpunk"><br><sub>cyberpunk</sub></td>
    <td width="25%"><img src="docs/media/style-pixel_art.webp" width="100%" alt="pixel art"><br><sub>pixel_art</sub></td>
    <td width="25%"><img src="docs/media/style-ink.webp" width="100%" alt="ink"><br><sub>ink</sub></td>
    <td width="25%"><img src="docs/media/style-painterly.webp" width="100%" alt="painterly"><br><sub>painterly</sub></td>
  </tr>
  <tr>
    <td width="25%"><img src="docs/media/style-flipbook_drawn.webp" width="100%" alt="flipbook drawn"><br><sub>flipbook_drawn</sub></td>
    <td width="25%"><img src="docs/media/style-hologram.webp" width="100%" alt="hologram"><br><sub>hologram</sub></td>
    <td width="25%"><img src="docs/media/style-retro_3d.webp" width="100%" alt="retro 3D"><br><sub>retro_3d</sub></td>
    <td width="25%"><img src="docs/media/style-storybook.webp" width="100%" alt="storybook"><br><sub>storybook</sub></td>
  </tr>
</table>

## How an effect is written

One JSON file of layers on a timeline. This 2D hit spark is a star-shaped flare that cools from white to orange,
and a burst of sparks:

```json
{
  "format": "maneki-vfx/0",
  "name": "hit_spark",
  "space": "2d",
  "duration": 0.36,
  "palette": { "core": "#ffffff", "primary": "#ffc23d", "secondary": "#ff4d12" },
  "preview": { "extent": 170 },
  "events": [
    { "type": "hit_stop", "at": 0.03, "duration": 0.05 },
    { "type": "shake", "at": 0.03, "amplitude": 6, "duration": 0.2 }
  ],
  "layers": [
    { "id": "flare", "type": "sprite", "role": "core", "life": 0.2,
      "size": { "curve": [[0, 80], [0.2, 240], [1, 150]], "ease": "out" },
      "opacity": { "curve": [[0, 1], [0.3, 1], [0.7, 0]] },
      "material": {
        "nodes": [
          { "id": "star", "op": "shape", "shape": "star", "points": 4, "radius": 0.9, "thickness": 0.12 },
          { "id": "halo", "op": "shape", "shape": "glow", "radius": 0.8, "thickness": 0.5 },
          { "id": "dim", "op": "math", "fn": "multiply", "a": "halo", "b": 0.6 },
          { "id": "body", "op": "math", "fn": "max", "a": "star", "b": "dim" },
          { "id": "cool", "op": "remap", "in": "life", "from": [0, 1], "to": [1, 0.4] },
          { "id": "hot", "op": "math", "fn": "multiply", "a": "body", "b": "cool" },
          { "id": "ramp", "op": "gradient_map", "in": "hot",
            "gradient": [[0, "$secondary"], [0.5, "$primary"], [1, "$core"]] }
        ],
        "color": "ramp",
        "alpha": "body",
        "emission": { "curve": [[0, 4], [1, 1.2]] }
      } },
    { "id": "sparks", "type": "burst", "role": "sparks", "start": 0.03, "count": 24,
      "speed": [600, 1300], "drag": 7, "gravity": 500,
      "lifetime": [0.15, 0.32], "size": [6, 11], "stretch": 0.05, "shape": "spark",
      "color": [[0, "$core"], [0.4, "$primary"], [1, "$secondary"]], "emission": 3 }
  ]
}
```

Curve times run 0 to 1 over a layer's life. Colors like `$core` come from the palette, so a style can recolor
them. Every field is in the [catalog](skills/maneki-vfx/references/catalog.md).

## How it works

- An effect is a JSON file: layers on a timeline, values that can change over time as curves, and each material
  as a small graph of shader nodes.
- The addon reads the file and compiles each material's graph into a Godot shader. Godot's shading language is a
  GLSL dialect, and Godot compiles it for your GPU like any other shader. You never write shader code.
- Particles are computed in the shader from a formula of time, with no simulation, so any frame can be shown
  directly and the same seed always draws the same frames.
- There is no engine fork and nothing to build: one addon folder and one autoload, `ManekiVfx`.

The detail is in [docs/how-it-works.md](docs/how-it-works.md).

## Play it in your game

```gdscript
ManekiVfx.spawn("res://vfx/hit_spark.vfx.json", self, position)
```

It plays once, frees itself, and emits `hit_stop`, `shake` and `cue` for your game to act on. Effects are cached,
so a later spawn of the same effect costs about 1 ms. `ManekiVfx.warm_up` pays the first spawn's cost, shader
compiles included, on a loading screen. More in [docs/in-your-game.md](docs/in-your-game.md).

## Docs

- [How it works](docs/how-it-works.md): the format, the shaders, the contact sheet, the design choices.
- [Examples](docs/examples.md): the 63 example effects, and how to preview them.
- [In your game](docs/in-your-game.md): spawning, signals, beams, effects that follow a skeleton, glow.
- [Limits](docs/limits.md): what it does not do yet.
- [Versions](docs/versioning.md): what a release may change, and what holds each promise.
- [Updating](docs/updating.md): update the skill and the addon, bring your files up to date, stay, or go back.
- [Development](docs/development.md): the layout, the tests, changing the format, releasing.
- The skill your agent reads: [SKILL.md](skills/maneki-vfx/SKILL.md) and its [references](skills/maneki-vfx/references/).

## Versions and support

- One version covers the addon, the skill and the plugin. A patch release (0.2.x) keeps every effect, style and
  `assets.json` that loaded before loading, and building the same. A minor release (0.3.0) may rename a field;
  the old name keeps working, with a warning, until the next minor release. Each release's tests load and build
  the files of every earlier release: [docs/versioning.md](docs/versioning.md).
- To update a project, two minutes: [docs/updating.md](docs/updating.md). `install-addon.sh --update` shows the
  changelog, backs up the old addon, and prints the one command that brings your files up to date.
- Needs Godot 4.7 or later. Which platforms each release has passed on is in [docs/versioning.md](docs/versioning.md).

## Maintenance

Pluh Inc. maintains maneki-vfx with a small team, as time allows. There is no promised response time. Report a
bug with the [bug form](https://github.com/francosae/maneki-vfx/issues/new/choose), read
[CONTRIBUTING.md](CONTRIBUTING.md) before you send a change, and report security problems as
[SECURITY.md](SECURITY.md) says. maneki-vfx collects nothing: the addon makes no network calls, and the skill's
scripts use the network only to clone a tagged release. If we stop maintaining it, this section will say so first.

## License

MIT, copyright Pluh Inc.: see [LICENSE](LICENSE). The Maneki name and the Maneki cat are not covered; see
[TRADEMARKS.md](TRADEMARKS.md). The fonts, the KayKit-based test fixture and the demo media are listed in
[THIRD_PARTY.md](THIRD_PARTY.md). maneki-vfx is not affiliated with or endorsed by the Godot Foundation.
