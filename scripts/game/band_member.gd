extends Node3D

const SPARE_INSTRUMENTS := {
	"marimba": preload("res://scenes/band/marimba.tscn"),
	"harp": preload("res://scenes/band/harp.tscn"),
	"wind": preload("res://scenes/band/wind.tscn"),
	"bow": preload("res://scenes/band/bow.tscn"),
	"chords": preload("res://scenes/band/chords.tscn"),
	"shaker": preload("res://scenes/band/shaker.tscn"),
}

@export_enum("guitar", "bass", "keys", "drummer") var role := "guitar"
@export var phase := 0.0

@onready var instrument := role
@onready var rig: Node3D = $Model
@onready var torso: Node3D = rig.find_child("Torso")
@onready var head: Node3D = torso.get_node("Head")
@onready var gear: Node3D = torso.get_node("Instrument") if role in ["guitar", "bass"] else $Instrument

var spare: Node3D
var upper: Array[Node3D] = []
var fore: Array[Node3D] = []
var hands: Array[Node3D] = []
var _strings: ImmediateMesh
var _vibration := PackedFloat32Array([0,0,0,0])
var _stroke := 1.0
var _power := 0.0
var _lane := 1.5
var _side := 1.0
var featured := false
var held := false
var calling := false
var _raised := 0.0


func _ready() -> void:
	for side in ["R", "L"]:
		upper.append(torso.get_node("Upper" + side))
		fore.append(upper.back().get_node("Fore" + side))
		hands.append(fore.back().get_node("Hand" + side))
	if gear.has_node("VibratingStrings"):
		_strings = gear.get_node("VibratingStrings").mesh


func play(lane: float, velocity: float, direction := 1.0) -> void:
	_lane = clampf(lane, 0, 3)
	_power = clampf(velocity, 0.25, 1.0)
	_side = direction
	_stroke = 0.0
	_vibration[roundi(_lane)] = _power


func _process(dt: float) -> void:
	if torso == null:
		return
	_stroke = minf(1.0, _stroke + dt * 3.8)
	var beat := Clock.beat * TAU
	var groove := sin(beat * 0.5 + phase)
	var hit := (1.0 - _stroke) * _power
	var lean := -0.106 if role=="guitar" else (0.13 if role=="bass" else 0.0)
	var attack := sin(_stroke * PI * 1.55) * hit
	torso.rotation = Vector3(-0.035 + 0.021 * groove - attack * 0.065,
			sin(beat * 0.125 + phase) * 0.042, lean + 0.033 * groove + attack * 0.082)
	var hip := Vector3(0,1.43,0)
	torso.position = hip - torso.basis*hip + Vector3.UP*(0.019*groove-0.027*hit)
	head.rotation = Vector3(0.10 + 0.048 * sin(beat + phase) + hit * 0.11,
			(0.18 if role=="guitar" else -0.13) + 0.23 * sin(beat * 0.0625 + phase), -torso.rotation.z * 0.62)
	var right := Vector3(-0.32,1.65,0.49)
	var left := Vector3(0.48,1.93,0.48)
	match instrument:
		"guitar", "bass":
			# Pick at the bridge; fret hand travels along the tilted neck.
			var fret := 0.61 + 0.096 * _lane + 0.034 * groove
			left = gear.transform * Vector3(fret,-0.014,0.123)
			right = gear.transform * Vector3(-0.13+0.035*hit, 0.052 + 0.025*groove - _side * (0.23*hit-0.39*attack), 0.148)
		"drummer", "drums":
			_raised = move_toward(_raised, float(calling), dt*3)
			var lift := 0.15 + 0.06 * groove
			right = Vector3(-0.43, 1.62+lift, 0.43)
			left = Vector3(0.29,1.83-0.06*groove+_raised*.62,0.46-_raised*.16)
			var tip := [Vector3(.64,2.15,.40),Vector3(.15,1.71,.49),Vector3(-.46,1.51,.44),Vector3(-.41,1.53,.44)]
			var contact: Vector3 = tip[roundi(_lane)]
			var swing := sin(PI*minf(1.0,_stroke*2.2))
			if contact.x > 0.0:
				left = left.lerp(contact+Vector3.UP*.16,hit) + Vector3.UP*swing*.28
			else:
				right = right.lerp(contact+Vector3.UP*.16,hit) + Vector3.UP*swing*.28
		"keys", "marimba":
			var key_x := lerpf(-.63, .63, _lane / 3.0)
			right = Vector3(minf(key_x,-.12) + .035*groove,1.82 - hit*.15,.63)
			left = Vector3(maxf(key_x,.12) + .035*groove,1.82 - hit*.15,.64)
		"wind":
			right = Vector3(-0.12,1.89-attack*.06,0.48)
			left = Vector3(0.11,2.22-attack*.05,0.46)
		"bow":
			left = Vector3(0.54,2.36,0.43)
			right = Vector3(-0.41 + 0.31*sin(beat+phase)*float(held),2.03,0.51)
		"harp":
			left = Vector3(0.40,2.10+0.13*groove,0.41)
			right = Vector3(-0.12+0.14*hit,1.71+0.21*_lane,0.46)
		"chords":
			var span := 0.32+0.14*sin(beat*0.5)*float(held)
			right = Vector3(-span,1.83,0.46)
			left = Vector3(span+0.08,1.94,0.48)
		"shaker":
			right = Vector3(-0.44,1.95+0.18*attack,0.49)
			left = Vector3(0.41,2.16-0.18*attack,0.43)
	if _strings and gear.visible:
		_strings.clear_surfaces()
		for lane in 4:
			_vibration[lane] = move_toward(_vibration[lane],0.0,dt*1.95)
			var amount := _vibration[lane]
			if amount < .015:
				continue
			_strings.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
			for j in 24:
				var t := j/23.0
				var x := lerpf(-0.27,1.17,t)
				var y := (lane-1.5)*.035 + .04*amount*sin(t*PI)*sin(t*PI*4.0+Clock.t*48.0)
				var width := .002+.004*amount
				_strings.surface_add_vertex(Vector3(x,y-width,.151))
				_strings.surface_add_vertex(Vector3(x,y+width,.151))
			_strings.surface_end()
	_arm(0,right)
	_arm(1,left)


func _along(direction: Vector3) -> Basis:
	var y := -direction.normalized()
	var x := y.cross(Vector3.BACK)
	if x.length_squared() < 0.0001:
		x = y.cross(Vector3.UP)
	x = x.normalized()
	return Basis(x, y, x.cross(y).normalized())


func _arm(i: int, target: Vector3) -> void:
	var shoulder := upper[i].position
	var ray := target - shoulder
	var d := clampf(ray.length(),0.08,0.999)
	var axis := ray.normalized()
	var pole := Vector3(-1.0 if i == 0 else 1.0, -0.38, -0.30)
	var bend := (pole - axis * pole.dot(axis)).normalized()
	var reach := (0.52*0.52 - 0.48*0.48 + d*d) / (2.0*d)
	var elbow := shoulder + axis*reach + bend * sqrt(maxf(0.0, 0.52*0.52-reach*reach))
	var ub := _along(elbow-shoulder)
	var fb := _along(shoulder+axis*d-elbow)
	upper[i].basis = ub
	fore[i].basis = ub.inverse() * fb
	var tilt := 0.25 if instrument not in ["drums","drummer"] else 0.12 + 0.52*(1.0-_stroke)
	var wrist := Basis(Vector3.RIGHT,tilt)
	if i == 1 and instrument in ["guitar","bass"]:
		wrist = Basis(Vector3.BACK,2.48) * Basis(Vector3.RIGHT,-0.65)
	elif instrument in ["drums","drummer"]:
		wrist = Basis(Vector3.UP,-0.62 if i==0 else 0.55) * Basis(Vector3.RIGHT,tilt)
	hands[i].basis = fb.inverse() * wrist


func show_instrument(which: String) -> void:
	if which == instrument:
		return
	instrument = which
	gear.visible = which in [role,"drums"] or (role == "guitar" and which == "lead")
	if spare:
		spare.queue_free()
		spare = null
	if gear.visible:
		return
	var scene: PackedScene = SPARE_INSTRUMENTS.get(which)
	if scene == null:
		return
	spare = scene.instantiate()
	torso.add_child(spare)
	if which == "shaker":
		for i in hands.size():
			var rattle: Node3D = spare.get_node(["RightRattle", "LeftRattle"][i])
			rattle.reparent(hands[i], false)
			spare.tree_exiting.connect(rattle.queue_free, CONNECT_ONE_SHOT)


func drum_spot(id: int) -> Vector3:
	var points := [Vector3(0.97,2.18,0.65),Vector3(0.16,1.73,0.88),Vector3(-0.49,1.49,0.64),Vector3(0,0.65,1.19)]
	return to_global(points[clampi(id,0,3)])


func key_spot(fraction: float) -> Vector3:
	return to_global(Vector3(lerpf(-0.86,0.86,fraction),1.66,0.68))


func touch_spot(local: Vector2) -> Vector3:
	return to_global(Vector3(local.x*0.53,1.82+local.y*0.55,0.52))
