@tool
extends "res://scripts/rig/stick_ik.gd"
## Solves the sculpt's fixed-length limbs after the animation players pose their controls.
@export_enum("guitar", "bass", "keys", "drummer") var seat := "guitar"
@export var repair_deformation := true

const DRUM_CONTACTS := {
	"crash": ["R", "Crash"], "floor": ["R", "Head_floor"], "tom1": ["R", "Head_tom1"],
	"tom2": ["L", "Head_tom2"], "hat": ["L", "HatTop"], "snare": ["L", "Head_snare"],
}
const HEAD_YAW := {"guitar": -0.045, "bass": 0.053, "keys": 0.0, "drummer": -0.018}
const BodySkin := preload("res://scripts/rig/concert_skin.gd")
const FINGERS := ["Thumb", "Index", "Middle", "Outer"]
const WRIST_FLEX := 0.85
const WRIST_ROLL := 0.49
const HEEL_LIFT := 0.16
const GESTURE_BLEND := 0.060

var _pluck_with_middle := false
var _pluck_mix := 0.0
var _last_targets := {}
var _from_targets := {}
var _transition_time := 0.0


func begin_gesture() -> void:
	if seat == "bass":
		_pluck_with_middle = not _pluck_with_middle
	# Keep the last resolved grip and target when switching or restarting a clip.
	_from_targets = _last_targets.duplicate()
	_transition_time = 0.0


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or sk.get_bone_count() == 0:
		return
	var rig := sk.get_node_or_null(rig_path)
	if rig == null:
		return
	var actor: Performer = null if Engine.is_editor_hint() else sk.get_parent() as Performer
	var beat := actor.beat + actor.phase if actor else 0.0
	var energy := actor.energy if actor else 0.0
	if actor and seat == "bass":
		_pluck_mix = move_toward(_pluck_mix, float(_pluck_with_middle), get_process_delta_time() * 25.0)
	if not _from_targets.is_empty():
		_transition_time += get_process_delta_time()
		if _transition_time >= GESTURE_BLEND:
			_from_targets.clear()
	_apply_layers(sk, rig)
	_pose_torso(sk, beat, energy)
	var inverse := sk.global_transform.affine_inverse()
	var hands := _anchor(sk, hand_anchor)
	for limb: Array in Spec.LIMBS:
		_solve_limb(sk, rig, inverse, limb, hands, energy)
	for side in ["R", "L"]:
		_pose_fingers(sk, rig, side, beat)
	var body := sk.get_node_or_null("Body") as BodySkin
	if body:
		body.update_correctives(sk, repair_deformation)


func _pose_torso(sk: Skeleton3D, beat: float, energy: float) -> void:
	if seat == "drummer":
		var hips := _bone(sk, "Hips")
		sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips) + Vector3(0, -0.154, -0.025))
	var breath := sin(beat * PI * 0.5 - 0.65)
	sk.set_bone_pose_scale(_bone(sk, "Belly"), Vector3(
		1.0 + breath * 0.012, 1.0 - breath * 0.008, 1.0 + breath * 0.019))
	var nod := cos(beat * TAU - 0.40)
	sk.set_bone_pose_rotation(_bone(sk, "Neck"), Quaternion.from_euler(Vector3(
		0.018 + 0.020 * nod + energy * 0.026,
		HEAD_YAW[seat] + sin(beat * PI * 0.25) * 0.038, breath * 0.021)))


func _solve_limb(sk: Skeleton3D, rig: Node, inverse: Transform3D, limb: Array, hands: Transform3D, energy: float) -> void:
	var upper := _bone(sk, limb[1])
	var lower := _bone(sk, limb[2])
	var end := _bone(sk, limb[3])
	var target := rig.get_node(limb[4]) as Node3D
	var pole := rig.get_node(limb[5]) as Node3D
	var arm := str(limb[0]).begins_with("arm")
	var side := "R" if limb[0].ends_with("r") else "L"
	var a := sk.get_bone_rest(lower).origin
	var b := sk.get_bone_rest(end).origin
	var follow := hands if arm else Transform3D.IDENTITY
	var dest: Vector3 = follow * (inverse * target.global_position) + offsets.get(limb[0], Vector3.ZERO)
	var hint := follow * (inverse * pole.global_position)
	var orientation: Quaternion
	var pitch := 0.0
	if arm:
		var control := rig.get_node("Wrist" + side) as FrogWrist
		orientation = hands.basis.get_rotation_quaternion() * RigMath.euler_q(control.grip_degrees) * control.quaternion
		if seat == "drummer":
			dest = _contact_wrist(sk, dest, side, orientation)
		var clavicle := _bone(sk, "Clavicle" + side)
		var parent := sk.get_bone_global_pose(sk.get_bone_parent(clavicle))
		var shoulder := sk.get_bone_global_pose(upper).origin
		var reach := smoothstep(0.35, 0.57, shoulder.distance_to(dest))
		var lift := clampf((dest.y - shoulder.y) * 0.5, -0.045, 0.15)
		var sign_x := -1.0 if side == "R" else 1.0
		var forward := clampf((parent.affine_inverse() * dest).z * 0.46, 0.05, 0.31)
		sk.set_bone_pose_rotation(clavicle, Quaternion.from_euler(Vector3(
			0, -sign_x * forward, sign_x * (lift + 0.09 * reach + energy * 0.025))))
	else:
		# Rotate about the ball of the foot so heel motion keeps a grounded toe.
		var yaw := Quaternion(Vector3.UP, -0.17 if side == "R" else 0.17)
		pitch = clampf((dest.y - 0.086) * 3.5, 0.0, HEEL_LIFT)
		orientation = yaw * Quaternion(Vector3.RIGHT, pitch)
		if seat != "drummer" or side == "L":
			dest.y = 0.086
			var ball := sk.get_bone_rest(_bone(sk, "Ball" + side)).origin
			dest += yaw * ball - orientation * ball

	var previous: Array = _from_targets.get(limb[0], [])
	if not previous.is_empty():
		var weight := smoothstep(0.0, GESTURE_BLEND, _transition_time)
		dest = (previous[0] as Vector3).lerp(dest, weight)
		orientation = (previous[1] as Quaternion).slerp(orientation, weight)
	_last_targets[limb[0]] = [dest, orientation]
	var pivot := sk.get_bone_global_pose(upper).origin
	var solved := RigMath.two_bone(pivot, dest, a.length(), b.length(), hint - pivot)
	var upper_ray: Vector3 = (solved[0] - pivot).normalized()
	var lower_ray: Vector3 = (solved[1] - solved[0]).normalized()
	var parent_q := sk.get_bone_global_pose(sk.get_bone_parent(upper)).basis.get_rotation_quaternion()
	var upper_q := _swing(parent_q, a.normalized(), upper_ray)
	sk.set_bone_pose_rotation(upper, parent_q.inverse() * upper_q)
	var lower_q := _swing(upper_q, b.normalized(), lower_ray)
	if arm:
		# Spread grip roll along the forearm. A single wrist rotation would twist
		# the forearm/palm blend through the entire grip angle at one joint.
		var roll := _twist_angle(lower_q, orientation, b.normalized())
		lower_q = Quaternion(lower_ray, clampf(roll * 0.66, -0.73, 0.73)) * lower_q
		if seat != "drummer":
			orientation = _limit_wrist(lower_q, orientation, b.normalized())
	var bend := upper_q.inverse() * lower_q
	var grip := lower_q.inverse() * orientation
	sk.set_bone_pose_rotation(lower, bend)
	sk.set_bone_pose_rotation(end, grip)
	var mid_deform := _bone(sk, ("ElbowDeform" if arm else "KneeDeform") + side)
	sk.set_bone_pose_rotation(mid_deform, Quaternion.IDENTITY.slerp(bend, 0.5))
	if arm:
		sk.set_bone_pose_rotation(_bone(sk, "WristDeform" + side), Quaternion.IDENTITY.slerp(grip, 0.5))
	else:
		sk.set_bone_pose_rotation(_bone(sk, "Ball" + side), Quaternion(Vector3.RIGHT, -pitch))


func _swing(reference: Quaternion, rest: Vector3, ray: Vector3) -> Quaternion:
	return (Quaternion(reference * rest, ray) * reference).normalized()


func _twist_angle(from: Quaternion, to: Quaternion, axis: Vector3) -> float:
	var delta := from.inverse() * to
	var projection := Vector3(delta.x, delta.y, delta.z).dot(axis)
	return wrapf(2.0 * atan2(projection, delta.w), -PI, PI)


func _limit_wrist(forearm: Quaternion, grip: Quaternion, rest_axis: Vector3) -> Quaternion:
	var axis := forearm * rest_axis
	var bend := Quaternion(axis, grip * rest_axis)
	var swing := Quaternion.IDENTITY.slerp(bend, minf(1.0, WRIST_FLEX / maxf(0.001, bend.get_angle())))
	var roll := _twist_angle(forearm, grip, rest_axis)
	return swing * Quaternion(axis, clampf(roll, -WRIST_ROLL, WRIST_ROLL)) * forearm


## The authored stroke supplies anticipation and rebound. During impact the
## tip follows the actual drum surface, accounting for the animated grip.
func _contact_wrist(sk: Skeleton3D, wrist: Vector3, side: String, grip: Quaternion) -> Vector3:
	var player := sk.get_parent().get_node("Play") as AnimationPlayer
	var spec: Array = DRUM_CONTACTS.get(String(player.current_animation), [])
	if spec.is_empty() or spec[0] != side:
		return wrist
	var t := player.current_animation_position - (0.012 if player.current_animation == &"crash" else 0.0)
	var weight := smoothstep(0.051, 0.080, t) * (1.0 - smoothstep(0.108, 0.151, t))
	if weight < 0.0001:
		return wrist
	var head := sk.get_parent().get_node("Gear/" + spec[1]) as MeshInstance3D
	var stick := sk.get_node("Stick_Hand" + side + "/Mesh") as MeshInstance3D
	var half_length := (stick.mesh as CapsuleMesh).height * 0.5
	var end_a := stick.transform * (Vector3.UP * half_length)
	var end_b := stick.transform * (Vector3.DOWN * half_length)
	var tip := grip * (end_a if end_a.z > end_b.z else end_b)
	var surface := head.mesh as CylinderMesh
	var head_at := sk.to_local(head.global_position)
	var delta := wrist + tip - head_at
	var on_head := Vector2(delta.x, delta.z).limit_length(surface.top_radius * 0.76)
	var impact := head_at + Vector3(on_head.x, surface.height * 0.5, on_head.y)
	return wrist.lerp(impact - tip, weight)


func _pose_fingers(sk: Skeleton3D, rig: Node, side: String, beat: float) -> void:
	var wrist := rig.get_node("Wrist" + side)
	var mirror := 1.0 if side == "R" else -1.0
	var release := 0.023 * sin(beat * PI + (0.65 if side == "R" else 0.0))
	for finger: String in FINGERS:
		var pressure := float(wrist.get(finger.to_lower()))
		if seat == "bass" and side == "R" and finger in ["Index", "Middle"]:
			var primary := maxf(wrist.index, wrist.middle)
			var secondary := minf(wrist.index, wrist.middle)
			pressure = lerpf(primary, secondary, _pluck_mix if finger == "Index" else 1.0 - _pluck_mix)
		var curl := clampf(pressure + release, 0.0, 1.0)
		var axis := Vector3(0.69, 0.0, mirror * 0.72).normalized()
		if finger == "Thumb":
			axis = Vector3(0.12, mirror * 0.60, mirror * 0.76).normalized()
		sk.set_bone_pose_rotation(_bone(sk, finger + side), Quaternion(axis, curl * 0.27))
		sk.set_bone_pose_rotation(_bone(sk, finger + "Tip" + side), Quaternion(axis, curl * 0.36))
