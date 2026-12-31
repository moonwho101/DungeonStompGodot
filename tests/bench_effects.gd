# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Headless CPU benchmark: simulate a full particle burst followed by 32 longer-lived sparks,
# then a full blood burst followed by 32 longer-lived blood drops.
# Run with: godot --headless --path . -s res://tests/bench_effects.gd
extends SceneTree


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	print("=== Effects CPU benchmark ===")
	var fx := Effects.new()
	root.add_child(fx)

	# --- Spark particles ---
	# Fill all slots; the last 32 are long-lived so they are still alive during the benchmark.
	for i in Effects.MAX_PARTICLES:
		fx.emit_particle(i, 0, 0, 1, 1, 1, 0xffffff, 1, 60.0 if i >= Effects.MAX_PARTICLES - 32 else 0.01)
	# Expire the short-lived particles in one tick, so only 32 survive.
	fx._update_particles(0.02)

	var spark_samples := PackedInt64Array()
	for _batch in 7:
		var start := Time.get_ticks_usec()
		for _frame in 120:
			fx._update_particles(1.0 / 90.0)
		spark_samples.append(Time.get_ticks_usec() - start)
	spark_samples.sort()
	print("Spark: %d submitted; median %.1f µs/update (7×120 updates at 90 Hz)" %
		[fx._p_mm.visible_instance_count, spark_samples[3] / 120.0])

	# --- Blood particles ---
	# Fill the blood pool; last 32 are long-lived.
	for i in Effects.MAX_BLOOD:
		var life := 60.0 if i >= Effects.MAX_BLOOD - 32 else 0.01
		fx._emit_blood(float(i % 10), 0.0, 0.0, 0.3, 0.5, 0.2, 1.0, 0.0, 0.0, 1.0, 1, life, 0.0, 0.0, 0.0, 1.0, 0.0, false)
	fx._update_blood(0.02)

	var blood_samples := PackedInt64Array()
	for _batch in 7:
		var start := Time.get_ticks_usec()
		for _frame in 120:
			fx._update_blood(1.0 / 90.0)
		blood_samples.append(Time.get_ticks_usec() - start)
	blood_samples.sort()
	print("Blood: %d submitted; median %.1f µs/update (7×120 updates at 90 Hz)" %
		[fx._b_mm.visible_instance_count, blood_samples[3] / 120.0])

	fx.free()
	quit()
