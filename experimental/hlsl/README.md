# HLSL node library (experimental)

`nodes.hlsl` is the shader node library of `addons/maneki_vfx/runtime/shaders/nodes.gdshaderinc` written in HLSL,
and `to_hlsl.gd` turns a compiled material's node calls into HLSL. Both are a sketch for a runtime outside Godot.
Neither has ever been compiled or run, and nothing in the addon uses them. `tests/unit/parity.gd` keeps the two
libraries' function lists in step.
