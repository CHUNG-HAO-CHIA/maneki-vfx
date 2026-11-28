vec2 user_swirl(vec2 uv, vec2 center, float twist, float radius) {
	vec2 d = uv - center;
	float k = clamp(1.0 - length(d) / max(radius, 0.0001), 0.0, 1.0);
	float a = radians(twist) * k * k;
	float c = cos(a);
	float s = sin(a);
	return center + vec2(c * d.x - s * d.y, s * d.x + c * d.y);
}
