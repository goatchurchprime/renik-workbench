@tool
extends RefCounted

# Private companion to RenIKSolver. Solver index zero is an extra root.
# The remaining indices follow the imported skeleton in its original order.
var _names := PackedStringArray(["SolverRoot"])
var _parents := PackedInt32Array([-1])
var _rests: Array[Transform3D] = [Transform3D.IDENTITY]
var _correction: Array[Quaternion] = [Quaternion.IDENTITY]

func _prepare(rig: Skeleton3D, roles: Dictionary, skip_hocks: bool) -> void:
	# Accumulate Godot's local humanoid axes in skeleton space. Only the
	# directions come from the profile. All joint locations come from the rig.
	var profile := SkeletonProfileHumanoid.new()
	var axes := {}
	for i in profile.bone_size:
		var parent_axes: Basis = axes.get(profile.get_bone_parent(i), Basis.IDENTITY)
		axes[profile.get_bone_name(i)] = parent_axes * profile.get_reference_pose(i).basis

	var aligned_rests: Array[Transform3D] = [Transform3D.IDENTITY]
	for i in rig.get_bone_count():
		var name := rig.get_bone_name(i)
		var role: String = roles.get(name, name)
		var parent := rig.get_bone_parent(i) + 1
		var rest := rig.get_bone_global_rest(i).orthonormalized()
		var aligned := rest
		# Thumb reference axes are rounded in the profile. Keep the skin's
		# own orientation for those joints and any non-humanoid bones.
		if not role.contains("Thumb"):
			aligned.basis = axes.get(role, rest.basis)
		# For a digitigrade leg the two-link solve spans knee to ankle.
		if skip_hocks and role in ["LeftFoot", "RightFoot"]:
			parent = rig.get_bone_parent(parent - 1) + 1
		if axes.has(role) and (role.ends_with("Arm") or role.ends_with("Leg")):
			var child := rig.get_bone_children(i)[0]
			if skip_hocks and role.ends_with("LowerLeg"):
				child = rig.get_bone_children(child)[0]
			var direction := (rig.get_bone_global_rest(child).origin - rest.origin).normalized()
			aligned.basis = Basis(Quaternion(aligned.basis.y, direction)) * aligned.basis
		aligned_rests.append(aligned)
		_correction.append((aligned.basis.inverse() * rest.basis).get_rotation_quaternion().normalized())
		_names.append(role)
		_parents.append(parent)
		_rests.append(aligned_rests[parent].affine_inverse() * aligned)

func _make_skeleton() -> Skeleton3D:
	var prepared := Skeleton3D.new()
	for i in _names.size():
		prepared.add_bone(_names[i])
		prepared.set_bone_parent(i, _parents[i])
		prepared.set_bone_rest(i, _rests[i])
	return prepared

func _wrist_offset(sk: Skeleton3D, side: String) -> Basis:
	var wrist := sk.global_transform * sk.get_bone_global_rest(sk.find_bone(side + "Hand"))
	var index := sk.global_transform * sk.get_bone_global_rest(sk.find_bone(side + "IndexProximal"))
	var little := sk.global_transform * sk.get_bone_global_rest(sk.find_bone(side + "LittleProximal"))
	var forward := ((index.origin + little.origin) * 0.5 - wrist.origin).normalized()
	var up := (little.origin - index.origin).cross(forward).normalized()
	return Basis(up.cross(-forward), up, -forward).inverse() * wrist.basis

func _apply_pose(sk: Skeleton3D, rig: Skeleton3D) -> void:
	for i in range(1, _correction.size()):
		var parent := _parents[i]
		var q := sk.get_bone_pose_rotation(i) * _correction[i]
		q = _correction[parent].inverse() * q
		var skin_parent := rig.get_bone_parent(i - 1)
		if skin_parent + 1 != parent:
			# Undo the skipped hock's rest rotation in the skin hierarchy.
			q = rig.get_bone_rest(skin_parent).basis.orthonormalized().get_rotation_quaternion().inverse() * q
		rig.set_bone_pose_rotation(i - 1, q.normalized())
	var hips := sk.find_bone("Hips")
	rig.set_bone_pose_position(hips - 1, sk.get_bone_pose_position(hips))
