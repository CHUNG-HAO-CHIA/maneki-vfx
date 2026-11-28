extends RefCounted

const T := preload("../lib/t.gd")
const Fx := preload("../lib/fx.gd")
const Sustain := preload("../../addons/maneki_vfx/runtime/sustain.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Lint := preload("../../addons/maneki_vfx/runtime/lint.gd")
const Vfx := preload("../../addons/maneki_vfx/maneki_vfx.gd")

const DT := 1.0 / 60.0


static func _layers() -> Array:
	return [
		Fx.sprite({"id": "glow", "start": 0.0, "life": 3.0, "opacity": {"curve": [[0, 0], [0.3, 1], [0.7, 1], [1, 0]]}, "material": {"emission": 2}}),
		{"type": "burst", "id": "stream", "start": 0.2, "life": 2.8, "rate": 40, "lifetime": [0.4, 0.6], "seed": 3},
		{"type": "burst", "id": "pop", "start": 0.8, "count": 10, "lifetime": [1.4, 1.5], "seed": 4},
		{"type": "burst", "id": "pulse", "start": 1.1, "count": 6, "lifetime": [1.2, 1.4], "seed": 5},
		Fx.sprite({"id": "tick", "start": 1.2, "life": 0.3, "material": {}}),
		Fx.sprite({"id": "fade", "start": 2.0, "life": 1.0, "opacity": {"curve": [[0, 1], [1, 0]]}, "material": {}}),
	]


static func _raw(extra: Dictionary = {}) -> Dictionary:
	var s := Fx.spec("3d", _layers(), {"duration": 3.0, "sustain": {"start": 1.0, "end": 2.0}})
	s.merge(extra, true)
	return s


static func _plan(raw: Dictionary) -> Dictionary:
	var r := Fx.check(raw)
	T.no_errors(r, "the sustained spec")
	return Sustain.plan(r.spec, Spec.effect_end(r.spec))


static func _without(snap: Dictionary, keys: Array) -> Dictionary:
	for id in snap:
		var params = snap[id].get("params")
		if params is Dictionary:
			for k in keys:
				params.erase(k)
	return snap


static func test_sustain_validates() -> void:
	T.no_errors(Fx.check(_raw()), "a sustain window")
	T.has_error(Fx.check(_raw({"sustain": {"start": 1.0}})), "sustain.end", "required", "end is required")
	T.has_error(Fx.check(_raw({"sustain": {"start": 1.0, "end": 3.5}})), "sustain.end", "after the effect's end", "end past the duration")
	T.has_error(Fx.check(_raw({"sustain": {"start": 1.0, "end": 1.01}})), "sustain.end", "not after start", "a window too short to loop")
	T.has_error(Fx.check(_raw({"sustain": {"start": 1.0, "end": 2.0, "length": 1}})), "sustain.length", "unknown field", "a misspelled field")
	T.has_error(Fx.check(_raw({"loop": true})), "sustain", "remove loop", "loop and sustain together")
	var r := Fx.check(Fx.spec("3d", [Fx.sprite()], {"preview": {"loops": 3}}))
	T.ok(r.warnings.any(func(w): return str(w).begins_with("preview.loops: only used")), "preview.loops without a window warns (%s)" % T.show(r.warnings))
	T.eq(Fx.check(_raw()).spec.preview.loops, 2, "preview.loops defaults to 2")


static func test_the_clock_maps_play_time_through_the_passes() -> void:
	var p := _plan(_raw())
	T.near(Sustain.clocks(p, -1, 0.5), [0.5, 0.5, 0], "the intro is plain time")
	T.near(Sustain.clocks(p, -1, 1.5), [1.5, 1.5, 0], "the first pass too")
	T.near(Sustain.clocks(p, -1, 2.25), [1.25, 2.25, 1], "held: the second pass goes back to start, and unrolled time keeps counting")
	T.near(Sustain.clocks(p, -1, 7.5), [1.5, 7.5, 6], "held, many passes later")
	T.near(Sustain.clocks(p, -1, 100000.25), [1.25, 100000.25, 99999], "held for a day, still exact", 1e-6)
	T.near(Sustain.clocks(p, 2, 2.25), [1.25, 2.25, 1], "planned for two passes: the second pass")
	T.near(Sustain.clocks(p, 2, 3.25), [2.25, 3.25, 2], "then the outro, from end")
	T.near(Sustain.clocks(p, 1, 2.25), [2.25, 2.25, 1], "one pass plays straight through")
	T.ok(is_inf(Sustain.play_length(p, -1)), "a held effect has no length")
	T.near(p.effect_end, 3.6, "the written effect ends when the stream's last particles die")
	T.near(Sustain.play_length(p, 2), 4.6, "two passes: one more second than written")
	var r := Fx.check(_raw())
	T.near(Sustain.play_length(p, 1), Spec.play_duration(r.spec), "one pass is the effect as written")


static func test_hit_stops_hold_once_in_the_intro_and_outro_and_every_pass() -> void:
	var raw := _raw({"events": [
		{"type": "hit_stop", "at": 0.5, "duration": 0.1}, {"type": "hit_stop", "at": 1.5, "duration": 0.2}, {"type": "hit_stop", "at": 2.5, "duration": 0.1},
	]})
	var p := _plan(raw)
	T.near(p.enter, 1.1, "the loop starts after the intro's hold")
	T.near(p.pass, 1.2, "a pass holds its own hit-stop")
	T.near(Sustain.clocks(p, -1, 2.8)[0], 1.5, "pass two reaches its hit-stop")
	T.near(Sustain.clocks(p, -1, 2.9)[0], 1.5, "and holds there")
	T.near(Sustain.clocks(p, -1, 3.1), [1.6, 2.6, 1], "then plays on")
	T.near(Sustain.clocks(p, 2, 4.1)[0], 2.5, "the outro holds too")
	T.near(Sustain.play_length(p, 2), 5.2, "two passes and every hold, then the particles' tail")
	T.near(Sustain.play_length(p, 1), Spec.play_duration(Fx.check(raw).spec), "one pass equals the plain play duration")


static func test_one_pass_draws_what_the_effect_as_written_draws() -> void:
	var held := Fx.player_from_dict(_raw())
	var plain_raw := _raw()
	plain_raw.erase("sustain")
	var plain := Fx.player_from_dict(plain_raw)
	if held == null or plain == null:
		return
	held.set_loops(1)
	T.near(held.duration(), plain.duration(), "the same length")
	for t in [0.0, 0.3, 0.9, 1.15, 1.5, 1.99, 2.4, 2.9, 3.3]:
		held.seek(t)
		plain.seek(t)
		T.eq(_without(Fx.snapshot(held, false), ["u_pass"]), _without(Fx.snapshot(plain, false), ["u_pass"]), "at %s s" % str(t))


static func test_a_held_effect_seeks_purely_and_its_curves_wrap() -> void:
	var p := Fx.player_from_dict(_raw())
	if p == null:
		return
	T.ok(p.is_held(), "a sustained effect starts held")
	T.ok(is_inf(p.duration()), "and has no end")
	for t in [0.4, 1.3, 2.6, 5.75]:
		p.seek(t)
		var a := Fx.snapshot(p)
		p.seek(9.0)
		p.seek(t)
		T.eq(Fx.snapshot(p), a, "seek(%s) is pure" % str(t))
	p.seek(1.3)
	var first: Dictionary = Fx.snapshot(p)["glow"]
	p.seek(4.3)
	var later: Dictionary = Fx.snapshot(p)["glow"]
	T.near(later.params.u_opacity, first.params.u_opacity, "a curve keyed on life is where it was a pass earlier")
	T.near(later.params.u_life, first.params.u_life, "so is life")
	T.near(later.params.u_time, first.params.u_time + 3.0, "time keeps counting across the wraps")
	T.ok(not Fx.snapshot(p)["fade"]["visible"], "the outro does not show while held")


static func test_a_stream_through_the_loop_keeps_its_clock_and_window() -> void:
	var p := Fx.player_from_dict(_raw())
	if p == null:
		return
	var stream = Fx.layer_by_id(p, "stream")
	T.eq(stream.sustain_mode, "stretched", "a stream across the window is stretched")
	p.seek(1.99)
	var before: float = stream.material.get_shader_parameter("u_t")
	p.seek(2.01)
	T.near(stream.material.get_shader_parameter("u_t"), before + 0.02, "no seam: its clock runs on across the wrap", 1e-4)
	T.near(stream.material.get_shader_parameter("u_window"), 2.8 + 1.0e9, "held: it emits as long as it is held", 1.0)
	p.set_loops(3)
	p.seek(2.5)
	T.near(stream.material.get_shader_parameter("u_window"), 4.8, "three passes: its window grows by two loops", 1e-4)
	p.seek(5.1)
	T.ok(stream.node.visible, "its last particles live on in the outro")


static func test_a_burst_born_in_the_intro_lives_across_the_wrap() -> void:
	var p := Fx.player_from_dict(_raw())
	if p == null:
		return
	var pop = Fx.layer_by_id(p, "pop")
	T.eq(pop.sustain_mode, "unrolled", "a burst born before the window")
	p.seek(2.1)
	T.ok(pop.node.visible, "is still alive after the wrap")
	T.near(pop.material.get_shader_parameter("u_t"), 1.3, "its particles are 1.3 s old, not reborn", 1e-5)
	p.seek(3.5)
	T.ok(not pop.node.visible, "and gone once they die")


static func _generation(u_t: float, gen: float, gens: float, window: float, passes: float) -> Array:
	var kn := floorf(u_t / window)
	var k := kn - fposmod(kn - gen, gens)
	return [k, u_t - k * window, k >= 0.0 and k < passes]


static func test_a_burst_inside_the_window_fires_every_pass_and_keeps_last_passes_particles() -> void:
	var p := Fx.player_from_dict(_raw())
	if p == null:
		return
	var pulse = Fx.layer_by_id(p, "pulse")
	T.eq(pulse.sustain_mode, "passes", "a burst inside the window")
	T.eq(pulse.pass_gens, 2, "lifetime 1.4 over a 1 s loop: two passes can be alive at once")
	T.eq(pulse.multimesh.instance_count, 12, "so it draws two copies of its 6 particles")
	T.ok(pulse.material.shader.code.contains("b.instance_seed += k * 7.31;"), "its shader picks each particle's pass")
	p.seek(2.15)
	T.ok(pulse.node.visible, "it is alive")
	var pass_uniform: Vector4 = pulse.material.get_shader_parameter("u_pass")
	T.near(pass_uniform, Vector4(1.0, 2.0, 1.0e9, 1.0), "loop length, copies, passes (held), on")
	var u_t: float = pulse.material.get_shader_parameter("u_t")
	T.near(u_t, 1.05, "1.05 s since its first firing", 1e-5)
	var older := _generation(u_t, 0.0, 2.0, 1.0, 1.0e9)
	var newer := _generation(u_t, 1.0, 2.0, 1.0, 1.0e9)
	T.eq([older[0], newer[0]], [0.0, 1.0], "copy 0 holds pass 0, copy 1 pass 1")
	T.near(older[1], 1.05, "pass 0's particles are 1.05 s old and still alive (lifetime 1.2-1.4)", 1e-5)
	T.near(newer[1], 0.05, "pass 1's just fired", 1e-5)
	p.seek(1.95)
	T.near(_generation(pulse.material.get_shader_parameter("u_t"), 0.0, 2.0, 1.0, 1.0e9)[1], 0.85, "at the end of pass 0 its particles are 0.85 s old", 1e-5)
	p.seek(2.05)
	var gen0 := _generation(pulse.material.get_shader_parameter("u_t"), 0.0, 2.0, 1.0, 1.0e9)
	T.near(gen0[1], 0.95, "after the wrap they are still counting, not reborn", 1e-5)
	p.set_loops(2)
	p.seek(3.15)
	T.near(pulse.material.get_shader_parameter("u_pass").z, 2.0, "two passes planned")
	T.eq(_generation(pulse.material.get_shader_parameter("u_t"), 0.0, 2.0, 1.0, 2.0)[2], false, "a third firing never happens")


static func test_release_plays_on_from_the_end_of_the_pass() -> void:
	var p := Fx.player_from_dict(_raw({"events": [
		{"type": "cue", "at": 0.5, "name": "intro"}, {"type": "cue", "at": 1.5, "name": "beat"}, {"type": "cue", "at": 2.5, "name": "outro"},
	]}))
	if p == null:
		return
	var log := {"cues": [], "started": [], "released": [], "finished": []}
	p.cue.connect(func(n): log.cues.append([n, snappedf(p.time(), 0.001)]))
	p.sustain_started.connect(func(): log.started.append(snappedf(p.time(), 0.001)))
	p.released.connect(func(): log.released.append(snappedf(p.time(), 0.001)))
	p.finished.connect(func(): log.finished.append(snappedf(p.time(), 0.001)))
	p.autofree = false
	p.play()
	var frames := 0
	while p.time() < 3.6 and frames < 1000:
		p._process(DT)
		frames += 1
	T.ok(p.is_playing() and p.is_held(), "held, it plays on past its written length")
	p.release()
	T.ok(not p.is_held(), "release ends the hold")
	T.near(p.duration(), 5.6, "at the end of the pass under way (the third, 3 to 4 s), then the outro and its particles", 1e-4)
	while p.is_playing() and frames < 1000:
		p._process(DT)
		frames += 1
	T.eq(log.started.size(), 1, "sustain_started once (%s)" % T.show(log.started))
	T.near(log.started[0] if log.started.size() > 0 else -1.0, 1.0, "when the playhead first reaches start", 0.02)
	T.eq(log.released.size(), 1, "released once (%s)" % T.show(log.released))
	T.near(log.released[0] if log.released.size() > 0 else -1.0, 4.0, "when the outro begins", 0.02)
	T.eq(log.cues.map(func(c): return c[0]), ["intro", "beat", "beat", "beat", "outro"], "a cue inside the window fires every pass")
	var want := [0.5, 1.5, 2.5, 3.5, 4.5]
	for i in mini(log.cues.size(), want.size()):
		T.near(log.cues[i][1], want[i], "cue %d within a frame of %s s" % [i, str(want[i])], DT + 0.001)
	T.eq(log.finished.size(), 1, "finished once, after the outro")
	T.near(log.finished[0] if log.finished.size() > 0 else -1.0, 5.6, "at the end", 0.02)


static func test_a_hit_stop_inside_the_window_holds_every_pass() -> void:
	var p := Fx.player_from_dict(_raw({"events": [{"type": "hit_stop", "at": 1.5, "duration": 0.1}, {"type": "shake", "at": 1.5, "amplitude": 0.2}]}))
	if p == null:
		return
	p.set_loops(3)
	var log := Fx.play_through(p)
	T.eq(log.hit_stop.size(), 3, "a hit_stop each pass (%s)" % T.show(log.hit_stop))
	T.eq(log.shake.size(), 3, "a shake each pass")
	p.seek(2.65)
	T.ok(p.core.shake_offset != Vector2.ZERO, "the second pass shakes")


static func test_spawn_options_plan_the_hold() -> void:
	var path := Fx.temp_file("held.vfx.json", JSON.stringify(_raw()))
	var looped: Node = Vfx.create(path, {"loops": 3})
	T.near(looped.duration(), 5.6, "loops 3: two extra passes")
	var timed: Node = Vfx.create(path, {"hold": 2.6})
	T.near(timed.duration(), 4.6, "hold 2.6 s: released in the second pass, the outro after it")
	var quick: Node = Vfx.create(path, {"hold": 0.2})
	T.near(quick.duration(), 3.6, "a tap in the intro plays the effect as written")
	var held: Node = Vfx.create(path)
	T.ok(held.is_held(), "no option: held until release()")
	for n in [looped, timed, quick, held]:
		n.free()


static func test_plain_loops_ignore_release() -> void:
	var p := Fx.player_from_dict(Fx.spec("3d", [Fx.sprite()], {"loop": true, "duration": 1.0}))
	if p == null:
		return
	T.allow_engine_errors()
	p.release()
	T.near(p.duration(), 1.0, "a plain loop keeps its length")
	T.ok(not p.is_held(), "and is not held")


static func test_sustain_lints() -> void:
	var raw := _raw()
	raw["layers"][0]["opacity"] = {"curve": [[0, 0], [0.3, 1], [0.6, 0.5], [1, 0]]}
	var lints := Lint.lint(Fx.check(raw).spec)
	T.ok(lints.any(func(w): return str(w).begins_with("Loops: layers[0] (\"glow\").opacity is 0.944 at the sustain window's start (1 s) and 0.417 at its end (2 s)")), "a curve that differs at the window's ends (%s)" % T.show(lints))
	raw = _raw()
	raw["layers"].append(Fx.sprite({"id": "half", "start": 0.5, "life": 1.0, "material": {}}))
	raw["layers"].append(Fx.sprite({"id": "late", "start": 1.5, "life": 1.0, "material": {}}))
	lints = Lint.lint(Fx.check(raw).spec)
	T.ok(lints.any(func(w): return str(w).contains("(\"half\") runs from 0.5 to 1.5 s and ends inside the sustain window")), "a layer that ends inside the window (%s)" % T.show(lints))
	T.ok(lints.any(func(w): return str(w).contains("(\"late\") starts inside the sustain window (1 to 2 s) and runs on to 2.5 s")), "a layer cut at every wrap (%s)" % T.show(lints))
	T.eq(lints.filter(func(w): return str(w).begins_with("Timing:") and str(w).contains("is long")), [], "a sustained effect is long on purpose")


static func test_the_long_one_shot_lint_does_not_assume_combat() -> void:
	var raw := Fx.spec("3d", [Fx.sprite({"life": 4.0, "opacity": {"curve": [[0, 1], [1, 0]]}}), {"type": "burst", "start": 0.1}], {"duration": 4.0})
	var lints := Lint.lint(Fx.check(raw).spec).filter(func(w): return str(w).begins_with("Timing:"))
	T.eq(lints.size(), 1, "a long one-shot still gets one Timing lint")
	T.ok(not str(lints[0]).contains("combat") and str(lints[0]).contains("sustain window"), "worded for any effect, with the sustain way out: %s" % str(lints[0]))
	raw["layers"][0]["role"] = "ambient"
	T.eq(Lint.lint(Fx.check(raw).spec).filter(func(w): return str(w).begins_with("Timing:") and str(w).contains("long")), [], "an ambient layer marks it long on purpose")


static func _held_log(p: Node) -> Dictionary:
	var log := {"cues": [], "released": [], "finished": [], "back": 0}
	p.cue.connect(func(n): log.cues.append(n))
	p.released.connect(func(): log.released.append(snappedf(p.time(), 0.001)))
	p.finished.connect(func(): log.finished.append(snappedf(p.time(), 0.001)))
	return log


static func _run(p: Node, log: Dictionary, until: float) -> void:
	var frames := 0
	var last: float = p.time()
	while p.is_playing() and p.time() < until and frames < 2000:
		p._process(DT)
		if p.time() < last:
			log.back += 1
		last = p.time()
		frames += 1


static func test_a_plan_that_lands_before_the_pass_under_way_ends_it_as_release_does() -> void:
	var path := "res://addons/maneki_vfx/examples/energy/held_beam_3d.vfx.json"
	for call in ["set_loops(1)", "hold_for(1.0)"]:
		var p: Node = Vfx.create(path)
		Fx.root().add_child(p)
		p.autofree = false
		var log := _held_log(p)
		p.play()
		_run(p, log, 3.0)
		var at: float = p.time()
		var pass_end: float = p.core.sustain_plan.enter + float(Sustain.pass_at(p.core.sustain_plan, at) + 1) * p.core.sustain_plan.pass
		if call == "set_loops(1)":
			p.set_loops(1)
		else:
			p.hold_for(1.0)
		T.ok(not p.is_held() and p.duration() > at, "%s at %.2f s: the hold ends, later than now (%s)" % [call, at, str(p.duration())])
		_run(p, log, 99.0)
		T.eq(log.back, 0, "%s: time() never goes back" % call)
		T.eq(log.released.size(), 1, "%s: released once (%s)" % [call, T.show(log.released)])
		T.near(log.released[0] if log.released.size() > 0 else -1.0, pass_end, "%s: at the end of the pass under way" % call, DT + 0.001)
		T.ok("shut_off" in log.cues, "%s: the outro plays its cue (%s)" % [call, T.show(log.cues)])
		T.eq(log.finished.size(), 1, "%s: finished once, after the outro" % call)
		p.free()
	var q: Node = Vfx.create(path)
	Fx.root().add_child(q)
	q.autofree = false
	var qlog := _held_log(q)
	q.set_loops(1)
	q.play()
	_run(q, qlog, 1.0)
	var planned: float = q.duration()
	q.set_loops(0)
	q.hold_for(0.0)
	q.set_loops(5)
	T.near(q.duration(), planned, "in the outro, the plan stays: set_loops and hold_for change nothing", 1e-6)
	_run(q, qlog, 99.0)
	T.eq([qlog.back, qlog.released.size(), qlog.finished.size()], [0, 1, 1], "and it ends as planned")
	q.free()
