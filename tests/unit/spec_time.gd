extends RefCounted

const T := preload("../lib/t.gd")
const Spec := preload("../../addons/maneki_vfx/runtime/spec.gd")
const Fx := preload("../lib/fx.gd")


static func _one_hold() -> Dictionary:
	return {"duration": 1.0, "events": [{"type": "hit_stop", "at": 0.3, "duration": 0.1}, {"type": "shake", "at": 0.3, "duration": 0.25}, {"type": "cue", "at": 0.5, "name": "x"}]}


static func _two_holds() -> Dictionary:
	return {"duration": 1.0, "events": [{"type": "hit_stop", "at": 0.6, "duration": 0.2}, {"type": "hit_stop", "at": 0.3, "duration": 0.1}]}


static func test_play_duration() -> void:
	T.near(Spec.play_duration({"duration": 1.0}), 1.0, "no events", 1e-9)
	T.near(Spec.play_duration(_one_hold()), 1.1, "one hold adds its duration; shake and cue add nothing", 1e-9)
	T.near(Spec.play_duration(_two_holds()), 1.3, "two holds", 1e-9)


static func test_effect_time_around_one_hold() -> void:
	var s := _one_hold()
	T.near(Spec.effect_time(s, 0.0), 0.0, "at 0", 1e-9)
	T.near(Spec.effect_time(s, 0.2), 0.2, "before the hold", 1e-9)
	T.near(Spec.effect_time(s, 0.3), 0.3, "at the start of the hold", 1e-9)
	T.near(Spec.effect_time(s, 0.35), 0.3, "inside the hold", 1e-9)
	T.near(Spec.effect_time(s, 0.3999), 0.3, "just before the end of the hold", 1e-9)
	T.near(Spec.effect_time(s, 0.4), 0.3, "at the end of the hold", 1e-9)
	T.near(Spec.effect_time(s, 0.5), 0.4, "after the hold", 1e-9)
	T.near(Spec.effect_time(s, 1.1), 1.0, "at the end of play", 1e-9)


static func test_effect_time_around_two_holds() -> void:
	var s := _two_holds()
	T.near(Spec.effect_time(s, 0.35), 0.3, "inside the first hold", 1e-9)
	T.near(Spec.effect_time(s, 0.5), 0.4, "between the holds", 1e-9)
	T.near(Spec.effect_time(s, 0.7), 0.6, "at the start of the second hold", 1e-9)
	T.near(Spec.effect_time(s, 0.8), 0.6, "inside the second hold", 1e-9)
	T.near(Spec.effect_time(s, 0.9), 0.6, "at the end of the second hold", 1e-9)
	T.near(Spec.effect_time(s, 0.95), 0.65, "after both holds", 1e-9)
	T.near(Spec.effect_time(s, 1.3), 1.0, "at the end of play", 1e-9)


static func test_effect_time_holds_at_the_same_moment() -> void:
	var s := {"duration": 1.0, "events": [{"type": "hit_stop", "at": 0.5, "duration": 0.1}, {"type": "hit_stop", "at": 0.5, "duration": 0.05}]}
	T.near(Spec.play_duration(s), 1.15, "both holds count", 1e-9)
	for p in [0.5, 0.55, 0.6, 0.64, 0.65]:
		T.near(Spec.effect_time(s, p), 0.5, "two holds at one moment act as one long hold (play %s)" % str(p), 1e-9)
	T.near(Spec.effect_time(s, 0.75), 0.6, "after them", 1e-9)


static func test_effect_time_is_continuous_and_never_goes_back() -> void:
	for s in [_one_hold(), _two_holds()]:
		var total := Spec.play_duration(s)
		var prev := 0.0
		var p := 0.0
		var bad := ""
		while p <= total + 1e-9 and bad == "":
			var e := Spec.effect_time(s, p)
			if e < prev - 1e-12:
				bad = "goes back at play %s: %s after %s" % [str(p), str(e), str(prev)]
			elif e - prev > 0.0005 + 1e-9:
				bad = "jumps at play %s: %s after %s" % [str(p), str(e), str(prev)]
			prev = e
			p += 0.0005
		T.ok(bad == "", "effect_time %s" % bad)


static func _end(layers: Array, extra: Dictionary = {}) -> Dictionary:
	var raw := Fx.spec("3d", layers, {"duration": 0.5})
	raw.merge(extra, true)
	var r := Fx.check(raw)
	T.no_errors(r, "spec for effect_end")
	return r.spec


static func test_effect_end_with_bursts() -> void:
	var sprite := Fx.sprite()
	T.near(Spec.effect_end(_end([sprite])), 0.5, "no burst: the duration", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "lifetime": [0.1, 0.2]}])), 0.5, "a one-shot burst that dies before the end", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.4, "lifetime": [0.2, 0.3]}])), 0.7, "a one-shot burst at 0.4 living up to 0.3", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.49, "lifetime": [0.6, 0.6]}])), 1.09, "a burst starting near the end", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.1, "rate": 10, "lifetime": [0.4, 0.6]}])), 1.1, "a rate burst emits until the end (its default life), then lives 0.6", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "rate": 10, "life": 0.2, "lifetime": [0.3, 0.3]}])), 0.5, "a rate burst that stops emitting at 0.2 and dies by 0.5", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "rate": 10, "life": 0.2, "lifetime": [0.3, 0.4]}])), 0.6, "a rate burst that stops at 0.2 and lives up to 0.4", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.3, "count": 10, "life": 0.1, "lifetime": [0.2, 0.25]}])), 0.65, "a one-shot burst spread over a 0.1 s window", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.4, "lifetime": [0.5, 0.5], "enabled": false}])), 0.5, "a disabled burst does not count", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "start": 0.4, "lifetime": [0.2, 0.3]}, {"type": "burst", "start": 0.2, "lifetime": [0.6, 0.7]}])), 0.9, "the latest of several bursts", 1e-9)
	T.near(Spec.effect_end(_end([{"type": "burst", "rate": 10, "lifetime": [2.0, 2.0]}], {"loop": true})), 0.5, "a looping effect ends at its duration", 1e-9)


static func test_play_duration_with_bursts_and_holds() -> void:
	var holds := {"events": [{"type": "hit_stop", "at": 0.1, "duration": 0.05}, {"type": "hit_stop", "at": 0.3, "duration": 0.1}, {"type": "cue", "at": 0.2, "name": "x"}]}
	var s := _end([{"type": "burst", "start": 0.4, "lifetime": [0.2, 0.3]}], holds)
	T.near(Spec.play_duration(s), 0.7 + 0.15, "effect_end plus every hold", 1e-9)
	T.near(Spec.effect_time(s, Spec.play_duration(s)), 0.7, "the end of play is the end of the effect's clock", 1e-9)
	var looping := _end([{"type": "burst", "rate": 10, "lifetime": [2.0, 2.0]}], {"loop": true, "events": [{"type": "hit_stop", "at": 0.1, "duration": 0.05}]})
	T.near(Spec.play_duration(looping), 0.55, "a loop's length is its duration plus its holds", 1e-9)
