extends RefCounted


static func to_hlsl(body: String) -> String:
	var out := body
	for pair in [["vec2", "float2"], ["vec3", "float3"], ["vec4", "float4"], ["mix(", "lerp("], ["fract(", "frac("]]:
		out = out.replace(pair[0], pair[1])
	var re := RegEx.new()
	re.compile("texture\\((u_[a-z0-9_]+), ")
	out = re.sub(out, "$1.Sample(mvfx_sampler, ", true)
	return out
