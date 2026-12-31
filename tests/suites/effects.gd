# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Pooled particles, blood, lights and floating text.
extends "res://tests/support/suite.gd"


func test_only_live_particles_are_drawn() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	for i in 2:
		var life := 0.01 if i == 0 else 1.0
		fx.emit_particle(i, 10, 0, 0, 0, 0, 0xff0000, 2, life)
		fx._emit_blood(i, 10, 0, 0, 0, 0, 1, 0, 0, 1, 2, life, 0, 0, 0, 1, 0, false)
	fx.update_pickup_effects(0.02)
	check(fx._p_mm.visible_instance_count == 1 and fx._p_buf[3] == 1.0,
		"only surviving spark is submitted, with its own transform")
	check(fx._b_mm.visible_instance_count == 1 and fx._b_buf[3] == 1.0 and fx._b_buf[16] == 1.0,
		"only surviving blood instance is submitted, with its own transform and softness")
	fx.free()


func test_full_pools_shrink_and_reuse_slots() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	for i in Effects.MAX_PARTICLES:
		fx.emit_particle(i, 10, 0, 0, 0, 0, 0xffffff, 1, 10.0 if i == Effects.MAX_PARTICLES - 1 else 0.01)
	for i in Effects.MAX_BLOOD:
		fx._emit_blood(i, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1,
			10.0 if i == Effects.MAX_BLOOD - 1 else 0.01, 0, 0, 0, 1, 0, false)
	fx.emit_particle(0, 10, 0, 0, 0, 0, 0xffffff, 1, 0.01)
	fx._emit_blood(0, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 0.01, 0, 0, 0, 1, 0, false)
	check(fx._p_alive == Effects.MAX_PARTICLES and fx._b_alive == Effects.MAX_BLOOD
		and fx._p_blocks[0] == Effects.EFFECT_BLOCK_SIZE and fx._b_blocks[0] == Effects.EFFECT_BLOCK_SIZE,
		"overwriting full pools preserves live slot counts")
	fx._update_particles(0.02)
	fx._update_blood(0.02)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_alive == 1 and fx._p_mm.visible_instance_count == 1
		and fx._p_buf.size() == Effects.MIN_EFFECT_CAPACITY * 16
		and fx._p_buf[3] == Effects.MAX_PARTICLES - 1,
		"sparse high-slot particle survives with a reduced upload buffer")
	check(fx._b_alive == 1 and fx._b_mm.visible_instance_count == 1
		and fx._b_buf.size() == Effects.MIN_EFFECT_CAPACITY * 20
		and fx._b_buf[3] == Effects.MAX_BLOOD - 1,
		"sparse high-slot blood survives with a reduced upload buffer")
	fx.emit_particle(7, 10, 0, 0, 0, 0, 0xffffff, 1, 10)
	fx._emit_blood(8, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 10, 0, 0, 0, 1, 0, false)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_alive == 2 and fx._p_buf[3] == 7.0 and fx._p_buf[19] == Effects.MAX_PARTICLES - 1
		and fx._b_alive == 2 and fx._b_buf[3] == 8.0 and fx._b_buf[23] == Effects.MAX_BLOOD - 1,
		"reused ring slots and high-slot survivors are submitted in slot order")
	fx.clear_world_effects()
	fx.emit_particle(9, 10, 0, 0, 0, 0, 0xffffff, 1, 10)
	fx._emit_blood(9, 10, 0, 0, 0, 0, 1, 0, 0, 1, 1, 10, 0, 0, 0, 1, 0, false)
	fx._update_particles(0.01)
	fx._update_blood(0.01)
	check(fx._p_mm.visible_instance_count == 1 and fx._b_mm.visible_instance_count == 1,
		"cleared effect block indexes accept new emissions")
	fx.free()


func test_blood_trails_are_drawn() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	for i in 64:
		fx._emit_blood(i, 100, 0, 0, 0, 0, 1, 0, 0, 1, 2, 10, 0, 0, 0, 0, 0, true)
	fx._update_blood(0.01)
	var blood_slots := 0
	for count in fx._b_blocks:
		blood_slots += count
	check(fx._b_alive > 64 and fx._b_alive == blood_slots
		and fx._b_mm.visible_instance_count == fx._b_alive
		and fx._b_buf.size() == fx._b_mm.instance_count * 20,
		"blood trails emitted during simulation are counted and submitted")
	fx.free()


func test_floating_text_rises_and_fades() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	fx.create_floating_text("pickup", Vector3.ZERO, "#ffffff")
	var label: Label3D = fx.floating_texts[0].label
	fx.update_pickup_effects(2.0)
	check(fx.floating_texts.size() == 1 and is_equal_approx(label.modulate.a, 1.0)
		and is_equal_approx(label.position.y, 54.0),
		"floating messages remain opaque for two seconds and rise slowly")
	fx.update_pickup_effects(0.5)
	check(is_equal_approx(label.modulate.a, 0.5) and is_equal_approx(label.outline_modulate.a, 0.5),
		"floating messages and outlines fade together")
	fx.update_pickup_effects(0.5)
	check(fx.floating_texts.is_empty() and label.is_queued_for_deletion(),
		"floating messages are removed after fading")
	fx.free()


func test_leaving_a_level_clears_effects() -> void:
	var fx := Effects.new()
	root.add_child(fx)
	fx.add_explosion_flash(Vector3.ZERO, 0xffffff, 100)
	var flash: Effects.LightSlot = fx.explosion_flashes[0].slot
	fx.create_floating_text("pickup", Vector3.ZERO, "#ffffff")
	fx.clear_world_effects()
	fx.update_pickup_effects(0.01)
	check(not flash.busy and fx.floating_texts.is_empty() and fx.explosion_flashes.is_empty()
		and fx._p_mm.visible_instance_count == 0 and fx._b_mm.visible_instance_count == 0,
		"changing worlds releases transient effects immediately")
	fx.free()


func test_spotlight_option_only_affects_spotlights() -> void:
	for enabled in [false, true]:
		var fx := Effects.new()
		fx.render_spotlights = enabled
		root.add_child(fx)
		for type in ["flicker", "spotlight"]:
			var src := Parsers.LightSource.new()
			src.type = type
			src.pos = Vector3(0, 160, 0)
			src.color = Vector3(14, 7, 0)
			fx.register_lamp(src)
		fx.update_lighting(0.0, 0.1, Vector3.ZERO)
		var point: Effects.Lamp = fx.lamps[0]
		var spot: Effects.Lamp = fx.lamps[1]
		check(point.slot != null and point.slot.light.visible, "spotlights option preserves point lights")
		check((spot.slot != null) == enabled, "spotlights option controls spotlight selection")
		check(fx._halo_mm.visible_instance_count == (2 if enabled else 1)
			and fx._core_mm.visible_instance_count == fx._halo_mm.visible_instance_count,
			"spotlights option controls both spotlight glow batches")
		var dynamic := fx.acquire_dynamic_light(0xffffff, 1000, 200)
		check(dynamic != null and dynamic.light.visible, "spotlights option preserves dynamic lights")
		fx.free()


func test_performance_switches_only_affect_rendering() -> void:
	for disabled in ["", "lamp-lights", "dynamic-lights", "glare"]:
		var fx := Effects.new()
		fx.render_lamp_lights = disabled != "lamp-lights"
		fx.render_dynamic_lights = disabled != "dynamic-lights"
		fx.render_lamp_glares = disabled != "glare"
		root.add_child(fx)
		var src := Parsers.LightSource.new()
		src.pos = Vector3(0, 160, 0)
		src.color = Vector3(14, 7, 0)
		fx.register_lamp(src)
		fx.update_lighting(0.0, 0.1, Vector3.ZERO)
		var lamp: Effects.Lamp = fx.lamps[0]
		check(lamp.slot != null and lamp.slot.light.visible == (disabled != "lamp-lights")
			and lamp.slot.light.light_energy > 0.0,
			"%s: lamp render comparison retains selection/flicker/fade simulation" % disabled)
		check((fx._halo_mm.visible_instance_count > 0) == (disabled != "glare")
			and fx._core_mm.visible_instance_count == fx._halo_mm.visible_instance_count,
			"%s: glare submission is independent of lamp lighting" % disabled)
		var slot := fx.acquire_dynamic_light(0xff6600, 1000, 200)
		check(slot != null and slot.busy and slot.light.visible == (disabled != "dynamic-lights"),
			"%s: dynamic comparison retains pool acquisition" % disabled)
		fx.set_dynamic_intensity(slot, 500)
		fx.release_dynamic_light(slot)
		check(not slot.busy and not slot.light.visible and slot.light.light_energy == 0.0,
			"%s: dynamic pool updates and release still work" % disabled)
		fx.clear_lamps()
		fx.free()
