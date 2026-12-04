extends Node3D

const ROLES := {"guitar":"electric_guitar","bass":"electric_bass","keys":"electric_keys","drummer":"drum_kit"}
const MATERIALS := {
	"Cloth":"323246", "Skin":"625E74", "Hair":"221F32", "Trim":"49485C",
	"Enamel":"EF784F", "Ivory":"FFF0CF", "Maple":"C98553", "Steel":"96ABAD",
	"Rubber":"242838", "Brass":"DAAF61",
}
var role := ""
var instrument := ""
var rig: Node3D
var torso: Node3D
var head: Node3D
var gear: Node3D
var spare: Node3D
var upper: Array[Node3D] = []
var fore: Array[Node3D] = []
var hands: Array[Node3D] = []
var _palette := {}
var _strings: ImmediateMesh
var _vibration := PackedFloat32Array([0,0,0,0])
var _phase := 0.0
var _stroke := 1.0
var _power := 0.0
var _lane := 1.5
var _side := 1.0
var featured := false
var held := false
var calling := false
var _raised := 0.0


func setup(which: String, phase: float) -> void:
	role = which
	instrument = which
	_phase = phase
	rig = _model(which)
	add_child(rig)
	torso = rig.find_child("Torso", true, false)
	head = rig.find_child("Head", true, false)
	for side in ["R", "L"]:
		upper.append(rig.find_child("Upper" + side, true, false))
		fore.append(rig.find_child("Fore" + side, true, false))
		hands.append(rig.find_child("Hand" + side, true, false))
	gear = _model(ROLES[role])
	if role in ["guitar", "bass"]:
		torso.add_child(gear)
		gear.position = Vector3(-0.24, 1.61, 0.37)
		gear.rotation.z = deg_to_rad(22 if role == "guitar" else 32)
		_strings = ImmediateMesh.new()
		Mat.mesh(gear,_strings,Mat.flat(Color("FFF2AA"),1.15))
	else:
		add_child(gear)
		if role == "keys":
			gear.position = Vector3(0,1.53,0.48)


func _model(asset: String) -> Node3D:
	var scene: PackedScene = load("res://assets/band/%s.glb" % asset)
	var node: Node3D = scene.instantiate()
	for mesh: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		for i in mesh.mesh.get_surface_count():
			var imported := mesh.mesh.surface_get_material(i)
			if imported == null:
				continue
			var key := imported.resource_name.get_slice(".", 0)
			if not _palette.has(key):
				var m := ShaderMaterial.new()
				m.shader = preload("res://shaders/band_ink.gdshader")
				var pigment := Color(MATERIALS.get(key,"69737F"))
				if key == "Enamel" and role == "bass":
					pigment = Color("67C9AE")
				m.set_shader_parameter("pigment", pigment)
				m.set_shader_parameter("figure", float(key in ["Skin","Cloth","Hair","Trim"]))
				_palette[key] = m
			mesh.set_surface_override_material(i, _palette[key])
	return node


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
	var groove := sin(beat * 0.5 + _phase)
	var hit := (1.0 - _stroke) * _power
	var lean := -0.106 if role=="guitar" else (0.13 if role=="bass" else 0.0)
	var attack := sin(_stroke * PI * 1.55) * hit
	torso.rotation = Vector3(-0.035 + 0.021 * groove - attack * 0.065,
			sin(beat * 0.125 + _phase) * 0.042, lean + 0.033 * groove + attack * 0.082)
	var hip := Vector3(0,1.43,0)
	torso.position = hip - torso.basis*hip + Vector3.UP*(0.019*groove-0.027*hit)
	head.rotation = Vector3(0.10 + 0.048 * sin(beat + _phase) + hit * 0.11,
			(0.18 if role=="guitar" else -0.13) + 0.23 * sin(beat * 0.0625 + _phase), -torso.rotation.z * 0.62)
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
			right = Vector3(-0.41 + 0.31*sin(beat+_phase)*float(held),2.03,0.51)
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
	spare = Node3D.new()
	torso.add_child(spare)
	spare.position = Vector3(0, 1.81, 0.39)
	var enamel := Mat.toon(Color("E8A657"), -1, 1.7, true)
	var ivory := Mat.flat(G.PAPER)
	var ink := Mat.toon(Color("263447"), -1, 1.1)
	match which:
		"marimba":
			spare.position = Vector3(0,1.54,.59)
			Mat.mesh(spare,Geo.box(1.66,.10,.38),ink,Vector3.ZERO)
			for i in 12:
				var h := lerpf(.50,.32,i/11.0)
				Mat.mesh(spare,Geo.box(.115,.075,h),enamel,Vector3((i-5.5)*.132,.092,0))
		"harp":
			_rod(Vector3(-0.45,-0.39,0),Vector3(0.42,0.82,0),0.052,enamel)
			_rod(Vector3(0.42,0.82,0),Vector3(0.45,-0.42,0),0.07,enamel)
			_rod(Vector3(-0.45,-0.39,0),Vector3(0.45,-0.42,0),0.09,enamel)
			for i in 7:
				var x := -0.30 + 0.104*i
				_rod(Vector3(x,-0.36,0),Vector3(x,-0.23+0.143*i,0),0.008,ivory)
		"wind":
			var pts := [Vector3(0.03,0.97,-0.12),Vector3(0.17,0.83,0.01),Vector3(0.20,0.44,0.10),Vector3(-0.05,-0.27,0.12),Vector3(-0.24,-0.32,0.13),Vector3(-0.33,-0.18,0.17),Vector3(-0.34,0.07,0.23)]
			for i in range(pts.size()-1):
				_rod(pts[i],pts[i+1],0.039+0.007*i,enamel)
			var bell := CylinderMesh.new()
			bell.top_radius = 0.20
			bell.bottom_radius = 0.075
			bell.height = 0.25
			Mat.mesh(spare,bell,enamel,pts.back()+Vector3.UP*0.1)
		"bow":
			Mat.mesh(spare,Geo.prism(12,0.20,0.11),enamel,Vector3(-0.12,0.41,0))
			Mat.mesh(spare,Geo.prism(12,0.16,0.11),enamel,Vector3(0.10,0.45,0))
			_rod(Vector3(0.07,0.45,0),Vector3(0.70,0.62,0),0.049,ink)
			_rod(Vector3(-0.41,-0.08,0.11),Vector3(0.18,0.85,0.11),0.018,ivory)
		"chords":
			for i in 10:
				Mat.mesh(spare,Geo.box(0.055,0.53 if i%2 == 0 else 0.47,0.25),ink if i%2 == 0 else ivory,Vector3(-0.27+i*0.059,0,0))
			for sign_value in [-1,1]:
				Mat.mesh(spare,Geo.box(0.16,0.65,0.32),enamel,Vector3(sign_value*0.36,0,0))
		"shaker":
			for i in 2:
				var rattle := Mat.mesh(spare,Geo.prism(14,0.10,0.15),enamel)
				rattle.reparent(hands[i],false)
				rattle.position = Vector3(0,-0.20,0.07)
				spare.tree_exiting.connect(rattle.queue_free,CONNECT_ONE_SHOT)


func _rod(a: Vector3,b: Vector3,r: float,mat: Material) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r
	cyl.bottom_radius = r
	cyl.height = a.distance_to(b)
	cyl.radial_segments = 10
	var m := Mat.mesh(spare,cyl,mat,(a+b)*0.5)
	m.basis = _along(b-a)


func drum_spot(id: int) -> Vector3:
	var points := [Vector3(0.97,2.18,0.65),Vector3(0.16,1.73,0.88),Vector3(-0.49,1.49,0.64),Vector3(0,0.65,1.19)]
	return to_global(points[clampi(id,0,3)])


func key_spot(fraction: float) -> Vector3:
	return to_global(Vector3(lerpf(-0.86,0.86,fraction),1.66,0.68))


func touch_spot(local: Vector2) -> Vector3:
	return to_global(Vector3(local.x*0.53,1.82+local.y*0.55,0.52))
