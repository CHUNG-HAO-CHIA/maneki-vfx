# Examples

Sixty-three effects ship in `addons/maneki_vfx/examples/`. They are the quality bar: the agent starts every new effect
from the closest one. Every layer in them names its role, and every example explains itself in `comment` fields.

| Folder | Effects |
|---|---|
| `examples/` | `slash_3d`, `impact_3d`, `embers_3d`, `slash_smear_2d`, `hit_spark_2d`, `magic_burst_2d` |
| `examples/combat/` | `explosion_3d`, `explosion_2d`, `ground_slam_3d`, `magic_missile_3d`, `meteor_crater_3d`, `muzzle_flash_3d`, `shockwave_2d` |
| `examples/magic/` | `summoning_circle_3d`, `buff_spirals_3d`, `level_up_3d`, `ice_burst_3d`, `dissolve_3d`, `electric_crackle_2d` |
| `examples/energy/` | `lightning_strike_3d`, `chain_lightning_3d`, `laser_3d`, `charged_beam_3d`, `held_beam_3d`, `shield_3d`, `portal_3d`, `speed_lines_2d` |
| `examples/environment/` | `torch_3d`, `campfire_3d`, `rain_3d`, `rain_sheet_2d`, `snow_3d`, `leaves_3d`, `dust_motes_3d`, `bubbles_2d`, `fog_bank_3d`, `god_rays_3d`, `waterfall_3d` |
| `examples/nature/` | `water_splash_3d`, `footstep_dust_3d`, `fireflies_3d`, `sandstorm_3d`, `heat_haze_3d`, `petals_2d`, `snow_2d` |
| `examples/feedback/` | `coin_burst_3d`, `heal_aura_3d`, `charge_up_3d` |
| `examples/screen/` | `low_health_pulse_2d` |
| `examples/styles/<style>/` | a `slash` and an `impact` made for each of `pixel_art`, `ink`, `painterly`, `flipbook_drawn`, `hologram`, `retro_3d`, `storybook` |

Effects that follow an animated model need a model and its motion, so their examples are test fixtures on a
small rig made of boxes, in `tests/fixtures/follow/`: a blade trail, sparks left behind the blade, an aura off
the body and a tether beam between a hand and the blade tip.

## Seeing them

From the repository, render every example into one page (it needs a display and a GPU):

```sh
skills/maneki-vfx/scripts/gallery.sh addons/maneki_vfx/examples --project .
```

The last line is the path of the index. Add `--styles all` to see each one under every style as well.

To play one in a window with a scrub slider, loop, slow motion and a style picker:

```sh
godot --path . res://addons/maneki_vfx/tools/preview.tscn -- --spec res://addons/maneki_vfx/examples/slash_3d.vfx.json
```

In the Godot editor, with the plugin on, the same previewer is Project > Tools > Preview VFX effect.
