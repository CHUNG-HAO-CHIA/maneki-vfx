extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")


static func test_too_many_layers_is_an_error_found_at_once() -> void:
	var ok := []
	for i in 128:
		ok.append(Fx.sprite())
	T.no_errors(Fx.check(Fx.spec("3d", ok)), "128 layers")
	var many := []
	for i in 20000:
		many.append({"type": "burst"})
	var t0 := Time.get_ticks_msec()
	var r := Fx.check(Fx.spec("3d", many))
	T.has_error(r, "layers", "an effect has at most 128", "20,000 layers")
	T.ok(Time.get_ticks_msec() - t0 < 3000, "the validator stops at the count instead of checking each layer (%d ms)" % (Time.get_ticks_msec() - t0))


static func test_an_effect_that_would_never_end_is_an_error() -> void:
	T.has_error(Fx.check(Fx.spec("3d", [{"type": "burst", "lifetime": [1e9, 1e9]}])), "layers[0].lifetime", "above the maximum 60", "a lifetime of 1e9 s")
	var holds := []
	for i in 200:
		holds.append({"type": "hit_stop", "at": 0.5, "duration": 1})
	T.has_error(Fx.check(Fx.spec("3d", [Fx.sprite()], {"events": holds})), "", "plays for 201 s", "200 holds of 1 s")
	T.no_errors(Fx.check(Fx.spec("3d", [{"type": "burst", "lifetime": [50, 60]}], {"duration": 60})), "60 s of particles after a 60 s effect is still allowed")
	T.no_errors(Fx.check(Fx.spec("3d", [Fx.sprite()], {"loop": true, "duration": 60, "events": holds.slice(0, 100)})), "a loop has no end to check")


static func test_the_stream_cap_and_the_particle_budget_warn() -> void:
	var r := Fx.check(Fx.spec("3d", [{"type": "burst", "rate": 2000, "lifetime": [30, 60]}], {"duration": 2}))
	T.ok(r.warnings.any(func(w): return str(w).begins_with("layers[0]: rate 2000 x its longest lifetime 60 s wants 120000 particles alive at once; a stream draws at most 4000")), "the silent cap is a warning now (%s)" % T.show(r.warnings))
	var heavy := []
	for i in 10:
		heavy.append({"type": "burst", "count": 4000, "ribbon": 0.2, "ribbon_segments": 32})
	var h := Fx.check(Fx.spec("3d", heavy))
	T.ok(h.warnings.any(func(w): return str(w).begins_with("Budget: the bursts draw up to 1320000 particle quads")), "a heavy effect gets a Budget warning (%s)" % T.show(h.warnings))
	T.eq(Fx.check(Fx.spec("3d", [{"type": "burst", "count": 400}])).warnings.filter(func(w): return str(w).begins_with("Budget:")), [], "an ordinary burst does not")
