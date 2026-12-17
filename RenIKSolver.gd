@tool
extends Node3D

@onready var _rig: Skeleton3D = $CalculationSkeleton
@onready var _placement = $CalculationSkeleton/Placement

# Initialize a fresh instance before adding it to the tree. Placement measures
# the skeleton in its own _ready(), before this wrapper's _ready() runs.
func initialize(avatar_skeleton: Skeleton3D) -> void:
	var rig: Skeleton3D = $CalculationSkeleton
	assert(not is_inside_tree() and rig.get_bone_count() == 0)
	rig.transform = avatar_skeleton.transform
	for i in avatar_skeleton.get_bone_count():
		rig.add_bone(avatar_skeleton.get_bone_name(i))
	for i in avatar_skeleton.get_bone_count():
		rig.set_bone_parent(i, avatar_skeleton.get_bone_parent(i))
		rig.set_bone_rest(i, avatar_skeleton.get_bone_rest(i))
	rig.reset_bone_poses()
	for bone in ["Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot", "Hips"]:
		var goal: Node3D = rig.get_node(bone + "Goal")
		goal.transform = rig.get_bone_global_rest(rig.find_bone(bone))
	for leg in [rig.get_node("LeftLeg"), rig.get_node("RightLeg")]:
		leg.assign_leg_defaults.call()

func _ready() -> void:
	# Placement enables these internal notifications in its own _ready().
	_placement.set_process_internal(false)
	_placement.set_physics_process_internal(false)
	_rig.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL

# World-space bone goals. The returned skeleton belongs to this instance.
func solve(delta: float, head: Transform3D, left_hand: Transform3D, right_hand: Transform3D,
		left_foot = null, right_foot = null) -> Skeleton3D:
	_rig.reset_bone_poses()
	$CalculationSkeleton/HeadGoal.global_transform = head
	$CalculationSkeleton/LeftHandGoal.global_transform = left_hand
	$CalculationSkeleton/RightHandGoal.global_transform = right_hand
	_placement.enable_left_foot_placement = left_foot == null
	_placement.enable_right_foot_placement = right_foot == null
	if left_foot != null:
		$CalculationSkeleton/LeftFootGoal.global_transform = left_foot
	if right_foot != null:
		$CalculationSkeleton/RightFootGoal.global_transform = right_foot

	_placement.update_placement(delta)
	_placement.interpolate_transforms(1.0)
	$CalculationSkeleton/Spine._process_modification()
	$CalculationSkeleton/LeftArm._process_modification()
	$CalculationSkeleton/RightArm._process_modification()
	$CalculationSkeleton/LeftLeg._process_modification()
	$CalculationSkeleton/RightLeg._process_modification()
	return _rig
