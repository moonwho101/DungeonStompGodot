# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

# Base class for the suites in tests/suites. Every method named test_* is a test; it may await.
extends RefCounted

static var _models: Parsers.ModelListParser

var tree: SceneTree
var root: Window
var verbose := false
var checks := 0
var failures := PackedStringArray()


static func clear_shared() -> void:
	_models = null


# Suites that read rendered pixels return true, and are skipped under --headless.
func needs_renderer() -> bool:
	return false


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
	elif verbose:
		print("         ", message)


# Prefer this over check() for plain comparisons: a failure shows both values.
func check_eq(got: Variant, expected: Variant, message: String) -> void:
	check(got == expected, message if got == expected else "%s: expected %s, got %s" % [message, expected, got])


# For table-driven tests: collect the offending cases, then report them all in one check.
func check_none(offenders: Array, message: String) -> void:
	check(offenders.is_empty(), message if offenders.is_empty() else "%s: %s" % [message, offenders])


func models() -> Parsers.ModelListParser:
	if _models == null:
		_models = Parsers.ModelListParser.new()
		_models.parse("bin/modellist.dat")
	return _models


func load_model(name: String) -> MD2Model:
	return MD2Model.load_for_def(models().get_model_by_name(name))


# Two triangles forming a flat parallelogram; `u` and `v` are its edges from `corner`.
func add_quad(world: CollisionWorld, corner: Vector3, u: Vector3, v: Vector3) -> void:
	world.add_triangle(corner, corner + v, corner + u + v)
	world.add_triangle(corner, corner + u + v, corner + u)
