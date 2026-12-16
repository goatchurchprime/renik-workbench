extends Node3D

@onready var root=get_tree().root
const KUN="res://assets/test_kun/Test-Kun.fbx"
const TALI="res://assets/talivali.glb"
var selected=0
var selector=OptionButton.new()
var spring_switch=CheckButton.new()
var picker=FileDialog.new()
var demo=true
var ground=StaticBody3D.new()
var ankle_buttons=[]
var ankle_baselines=[null,null]
var refresh_pose=false
var current_row=[]


const Placement = preload("addons/renik/renik_placement.gd")
const Limb = preload("addons/renik/renik_limb.gd")
const Spine = preload("addons/renik/renik_spine.gd")
const NAMES = ["Head","LeftHand","RightHand","LeftFoot","RightFoot","Hips"]
var sk: Skeleton3D
var targets: Array[Node3D]
var place: RenIKPlacement3D
var offsets: Array[Basis]
var avatar: Dictionary

const AQUA = Color("51e4d3")
const GOLD = Color("ffbd57")
const PINK = Color("ff728b")
const BLUE = Color("73baff")
const WHITE = Color("edf5ff")
const MODES = ["Falling","Standing","Forward","Backward","Lying","Sideways","Other"]
const PHASES = ["Contact","Lift","Rising","Apex","Drop","Landing"]
const TUNING = [
	["Step pace","step_pace",0.004,0.045,0.001],
	["Balance threshold","balance_threshold",0.001,0.12,0.001],
	["Turn threshold °","rotation_threshold",10,90,1],
	["Crouch ratio","crouch_ratio",0.1,0.8,0.01],
	["Hunch ratio","hunch_ratio",0.15,1.0,0.01],
	["Hip follows head","hip_follow_head_influence",0,1,0.01],
	["Floor height (m)","floor_height",-0.15,0.45,0.005],
	["Lift height","lift_vertical",0,0.25,0.005],
	["Apex height","apex_vertical",0,0.25,0.005],
	["Contact ease","contact_point_ease",0,1,0.01],
]
var stage=Node3D.new()
var camera=Camera3D.new()
var rig: Skeleton3D
var model: Node3D
var correction=[]
var world_rest=[]
var scale_factor=1.0
var walk=[]
var times=PackedFloat64Array()
var floor_poses=[]
var mode=0
var start=0.0
var stop=8.0
var now=0.0
var running=true
var rate=1.0
var at=-1
var dirty=true
var paused_at=-1.0
var angle=0.55
var tilt=0.26
var zoom=2.88
var trace=[]
var prints=[]
var planted=[false,false]
var values={}
var defaults={}
var knobs=[]
var menu=OptionButton.new()
var status: Label
var time_label: Label
var timeline=HSlider.new()
var play: Button
var ink=ImmediateMesh.new()
var layers={}

var ready_to_step=false
var goal_ids=[]
var joints=[]
var foot_y=0.0
var test_mode=false
var springs: SpringBoneSimulator3D
var steering_panel: PanelContainer
var steering_knobs=[]
var steering=[1.45,0.0,0.0,0.18,0.022]
var drive_samples=[]
var path_origin=Vector3.ZERO
var heading=0.0
var swing_phase=0.0
var spring_t=-1.0
var default_gaits=[]
var drive_level=0.0
var grid_node=MeshInstance3D.new()

func _ready():
	_run.call_deferred()

func _rest(n):
	return sk.global_transform * sk.get_bone_global_rest(sk.find_bone(n))

func _setup(a):
	sk = Skeleton3D.new()
	sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	root.add_child(sk)
	sk.rotation.y = PI
	for i in a.parents.size():
		sk.add_bone(a.bone_names[i])
		sk.set_bone_parent(i,int(a.parents[i]))
		var t = a.rest_local[i]
		t.origin *= a.get("scale",1.0)
		sk.set_bone_rest(i,t)
	sk.reset_bone_poses()
	targets.clear()
	offsets.clear()
	for n in NAMES:
		var marker = Marker3D.new()
		marker.name = n+"Goal"
		sk.add_child(marker)
		marker.global_transform = _rest(n)
		targets.append(marker)
	offsets.append(_rest("Head").basis)
	for side in ["Left","Right"]:
		var wrist = _rest(side+"Hand")
		var idx = _rest(side+"IndexProximal").origin
		var little = _rest(side+"LittleProximal").origin
		var f = ((idx+little)*0.5-wrist.origin).normalized()
		var up = (little-idx).cross(f).normalized()
		offsets.append(Basis(up.cross(-f),up,-f).inverse()*wrist.basis)
	place = Placement.new()
	place.armature_skeleton_path = ".."
	place.armature_head_target = "../HeadGoal"
	place.armature_hip_target = "../HipsGoal"
	place.armature_left_foot_target = "../LeftFootGoal"
	place.armature_right_foot_target = "../RightFootGoal"
	place.enable_hip_placement = true
	sk.add_child(place)
	place.set_process_internal(false)
	place.set_physics_process_internal(false)
	var spine = Spine.new()
	spine.head_target = targets[0]
	spine.hip_target = targets[5]
	sk.add_child(spine)
	for i in 4:
		var limb = Limb.new()
		limb.preset = i
		if i >= 2:
			limb.assign_leg_defaults.call()
		limb.target = targets[i+1]
		sk.add_child(limb)

func _vec(v):
	return Vector3(v[0],v[1],v[2])

func _october(path):
	var f = FileAccess.open(path,FileAccess.READ)
	if not f: return []
	var mounts = [
		Transform3D(Basis(Vector3.RIGHT,deg_to_rad(20.6)),Vector3(0.007,-0.00182941,0.1019482))*Transform3D(Basis(Quaternion(0.412323,0.357595,0.541477,-0.639467).normalized()),Vector3(-0.041045,0.057963,0.045282)),
		Transform3D(Basis(Vector3.RIGHT,deg_to_rad(20.6)),Vector3(-0.007,-0.00182941,0.1019482))*Transform3D(Basis(Quaternion(-0.359301,-0.404860,-0.618847,0.569228).normalized()),Vector3(0.041038,0.057975,0.045277))]
	var frames = []
	var frame = {}
	var start = -1
	var order = ["head","left","right"]
	while f.get_position()<f.get_length():
		var s = f.get_line().split(" ",false)
		if s.is_empty(): continue
		match s[0]:
			"FRAME":
				if s.size()<3: return []
				if start<0: start=int(s[2])
				frame={"time":(int(s[2])-start)*0.000001}
			"GRIP","POSE":
				if s.size()<12: return []
				var k = s[2].replace('"','')
				var tr = Transform3D(Basis(Quaternion(float(s[8]),float(s[9]),float(s[10]),float(s[11])).normalized()),Vector3(float(s[5]),float(s[6]),float(s[7])))
				if int(s[3]) & 3 != 3: continue
				if s[0]=="GRIP":
					k="left" if "Left" in s[1] else "right"
					tr=tr*mounts[0 if k=="left" else 1]
				frame[k]=tr
			"END_FRAME":
				if not frame.has_all(["time","head","left","right"]): continue
				var row = []
				for k in order: row.append(frame[k])
				# Keep missing samples explicit so each ankle can fall back separately.
				row.append(frame.get("left_ankle"))
				row.append(frame.get("right_ankle"))
				frames.append([frame.time,row])
	return frames

func _run():
	root.title="RenIK   /   Motion workbench"
	root.size=Vector2i(1340,840)
	root.content_scale_size=Vector2i(1280,800)
	root.content_scale_mode=Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect=Window.CONTENT_SCALE_ASPECT_EXPAND
	test_mode=OS.get_cmdline_user_args().has("--check")
	root.add_child(stage)
	_environment()
	if not _load_rig():
		get_tree().quit(1)
		return
	_reset()
	for k in TUNING:
		var v=0.0
		if k[1]!="floor_height":
			v=place.get(k[1]) if k[1] in place else place.forward_gait.get(k[1])
		defaults[k[1]]=rad_to_deg(v) if k[1]=="rotation_threshold" else v
	values=defaults.duplicate()
	for gait in [place.forward_gait,place.sideways_gait,place.backward_gait]:
		default_gaits.append(gait.duplicate())
	_ui()
	_demo()
	_select(1)
	await get_tree().physics_frame
	await get_tree().physics_frame
	if test_mode:
		_check()
		return
	ready_to_step=true

func _load_rig():
	correction.clear()
	world_rest.clear()
	joints.clear()
	goal_ids.clear()
	if model: model.free()
	var reference=load(KUN).instantiate()
	var ref_rig=reference.find_children("*","Skeleton3D",true,false)[0]
	model=reference if selected==0 else load(TALI).instantiate()
	stage.add_child(model)
	model.rotation.y=PI
	rig=model.find_children("*","Skeleton3D",true,false)[0]
	rig.reset_bone_poses()
	rig.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	springs=SpringBoneSimulator3D.new()
	rig.add_child(springs)
	spring_switch.visible=selected==1
	springs.active=spring_switch.button_pressed
	var roles={}
	if selected==1:
		# The source eye shader exports constant white emission over the iris map.
		for mesh in model.find_children("*","MeshInstance3D",true,false):
			for surface in mesh.mesh.get_surface_count():
				var material=mesh.mesh.surface_get_material(surface)
				if material and material.resource_name=="EyeColor":
					var eye=material.duplicate()
					eye.emission_enabled=false
					mesh.set_surface_override_material(surface,eye)
		var chains=[["c_tail_00.x","c_tail_07.x"]]
		for side in [".l",".r"]:
			for ear in ["001","002"]:
				chains.append(["c_ear_01_dupli_"+ear+side,"c_ear_04_dupli_"+ear+side])
		springs.set_setting_count(chains.size())
		for i in chains.size():
			springs.set_root_bone_name(i,chains[i][0])
			springs.set_end_bone_name(i,chains[i][1])
			springs.set_extend_end_bone(i,false)
			springs.set_stiffness(i,1.0)
			springs.set_drag(i,0.4)
			springs.set_gravity(i,0.0)
		roles={"root.x":"Hips","head.x":"Head","neck.x":"Neck","spine_01.x":"Spine","spine_02.x":"Chest","spine_03.x":"UpperChest"}
		for side in ["Left","Right"]:
			var suffix=".l" if side=="Left" else ".r"
			var parts={"shoulder":"Shoulder","arm_stretch":"UpperArm","forearm_stretch":"LowerArm","hand":"Hand","c_thigh_b":"UpperLeg","thigh_stretch":"LowerLeg","foot":"Foot","toes_01":"Toes","index1":"IndexProximal","pinky1":"LittleProximal"}
			for key in parts: roles[key+suffix]=side+parts[key]
	# A separate pose skeleton keeps the imported skin and rest transforms intact.
	avatar={"bone_names":["SolverRoot"],"rest_local":[Transform3D.IDENTITY],"parents":[-1]}
	world_rest.append(Transform3D.IDENTITY)
	correction.append(Quaternion.IDENTITY)
	for i in rig.get_bone_count():
		var n=rig.get_bone_name(i)
		var role=roles.get(n,n)
		var parent=rig.get_bone_parent(i)+1
		var rest_world=rig.get_bone_global_rest(i).orthonormalized()
		var aligned=rest_world
		var ref=ref_rig.find_bone(role)
		if ref>=0: aligned.basis=ref_rig.get_bone_global_rest(ref).basis.orthonormalized()
		# Keep the hock at rest and span knee to ankle in the two-link solver.
		if selected==1 and role.ends_with("Foot"): parent=rig.get_bone_parent(parent-1)+1
		if role.ends_with("Arm") or role.ends_with("Leg"):
			var child=rig.get_bone_children(i)[0]
			if selected==1 and role.ends_with("LowerLeg"): child=rig.get_bone_children(child)[0]
			var direction=(rig.get_bone_global_rest(child).origin-rest_world.origin).normalized()
			aligned.basis=Basis(Quaternion(aligned.basis.y,direction))*aligned.basis
		world_rest.append(aligned)
		correction.append((aligned.basis.inverse()*rest_world.basis).get_rotation_quaternion().normalized())
		avatar.bone_names.append(role)
		avatar.parents.append(parent)
		avatar.rest_local.append(world_rest[parent].affine_inverse()*aligned)
		if parent>0 and ref>=0: joints.append(i+1)
	if reference!=model: reference.free()
	for n in NAMES:
		var id=avatar.bone_names.find(n)
		assert(id>=0,n)
		goal_ids.append(id)
	foot_y=world_rest[goal_ids[3]].origin.y
	scale_factor=world_rest[goal_ids[0]].origin.y/1.6942
	return true

func _switch_avatar(index):
	selected=index
	selector.select(index)
	_load_rig()
	_reset()
	dirty=true

func _tune(key,value):
	if key=="floor_height":
		ground.position.y=value
		ground.force_update_transform()
	elif key in place:
		place.set(key,deg_to_rad(value) if key=="rotation_threshold" else value)
	else:
		var gaits=[place.forward_gait,place.sideways_gait,place.backward_gait]
		for i in 3:
			var v=default_gaits[i].get(key) if is_equal_approx(value,defaults[key]) else value
			gaits[i].set(key,v)

func _reset():
	path_origin=Vector3.ZERO
	heading=0.0
	swing_phase=0.0
	drive_level=0.0
	spring_t=-1.0
	if is_instance_valid(sk): sk.free()
	_setup(avatar)
	place.floor_offset=foot_y/place.left_leg_length
	for key in values: _tune(key,values[key])
	trace.clear()
	prints.clear()
	planted=[false,false]
	at=-1

func _sample(i):
	if mode==0: return walk[i][1]
	if mode>=3:
		var row=[]
		for k in [6,22,49]:
			var tr=floor_poses[mode-3].godot_xrbody_joints[k].transform
			row.append(Transform3D(Basis(_vec(tr.basis_x),_vec(tr.basis_y),_vec(tr.basis_z)),_vec(tr.origin)))
		return row
	if mode==2:
		return _desktop_targets(Vector3(0.16*sin(i/20.0),0,0),Basis(),0,0)
	# The steering strip is sampled at the same 60 Hz as placement. Seeking
	# replays previous inputs, and dragging overwrites only the future.
	if i>=drive_samples.size(): drive_samples.append(steering.duplicate())
	var command=drive_samples[i]
	var speed=command[0]
	var azimuth=deg_to_rad(command[1])
	var distance=speed/60.0 if i>0 else 0.0
	var turn=distance*command[2]
	var chord=distance if absf(turn)<0.000001 else 2.0*sin(turn*0.5)/command[2]
	path_origin+=Vector3.FORWARD.rotated(Vector3.UP,heading+azimuth+turn*0.5)*chord
	heading=wrapf(heading+turn,-PI,PI)
	if i>0:
		drive_level=lerpf(drive_level,clampf(absf(speed)/1.45,0,1.35),0.18)
		# Follow the previous placement tick without snapping on a gait change.
		swing_phase+=TAU*absf(distance)/1.55
		if absi(place.walk_state) in [2,3,5]:
			var phase=TAU*place.step_progress+(PI if speed<0 else 0.0)
			swing_phase=lerp_angle(swing_phase,phase,0.20)
	var swing=-drive_level*command[3]*cos(swing_phase)
	var bob=drive_level*command[4]*cos(2.0*swing_phase)
	return _desktop_targets(path_origin,Basis(Vector3.UP,heading),swing,bob)

func _desktop_targets(origin,facing,swing,bob):
	# Use a neutral grip frame with fingers down and little fingers behind
	# the index fingers. The per-hand rest offsets then produce opposed palms.
	var body=origin/scale_factor+Vector3.UP*1.6942
	var head=Transform3D(facing*Basis(Vector3.RIGHT,-bob*0.55),body+Vector3.UP*bob)
	var row=[head]
	for side in [-1,1]:
		var travel=swing*side
		var arm_angle=asin(clampf(travel/0.47,-0.9,0.9))
		var pos=Vector3(side*0.315,-0.63+0.47*(1.0-cos(arm_angle))+bob*0.45,-0.09+travel)
		var grip=facing*Basis(Vector3.RIGHT,0.18-arm_angle)*Basis(Vector3.BACK,Vector3.RIGHT,Vector3.UP)
		row.append(Transform3D(grip,body+facing*pos))
	return row

func _ankle_goal(sample,side):
	# October starts standing. Preserve measured lift relative to that stance
	# while placing each avatar's ankle at its own height above the floor.
	var tr:Transform3D=sample
	tr.origin*=scale_factor
	tr.origin.y+=ground.position.y+foot_y-ankle_baselines[side]*scale_factor
	tr.basis*=_rest(NAMES[side+3]).basis
	return tr

func _advance(row,dt,t,record=true):
	sk.reset_bone_poses()
	for i in 3:
		var tr:Transform3D=row[i]
		tr.origin*=scale_factor
		if mode<3: tr.basis*=offsets[i]
		targets[i].global_transform=tr
	var tracked=[false,false]
	for side in 2:
		var id=side+3
		tracked[side]=mode==0 and not demo and row[id]!=null and ankle_buttons[side].button_pressed
		if tracked[side]:
			targets[id].global_transform=_ankle_goal(row[id],side)
	place.enable_left_foot_placement=not tracked[0]
	place.enable_right_foot_placement=not tracked[1]
	place.update_placement(dt)
	place.interpolate_transforms(1.0)
	for child in sk.get_children():
		if child is SkeletonModifier3D: child._process_modification()
	if not record: return
	current_row=row
	var goals=[]
	var actual=[]
	for i in 6:
		goals.append(targets[i].global_position)
		actual.append(sk.global_transform*sk.get_bone_global_pose(goal_ids[i]).origin)
	var state=absi(place.walk_state)
	var phases=[place.left_loop_state,place.right_loop_state]
	var anchors=[place.left_stand,place.right_stand]
	var grounds=[place.left_ground,place.right_ground]
	for i in 2:
		var contact=not tracked[i] and grounds[i]!=null and (state==1 or (state in [2,3,5] and phases[i] in [0,5]))
		if contact and not planted[i]: prints.append([t,anchors[i],i])
		planted[i]=contact
	trace.append([t,goals,actual,phases,planted.duplicate(),tracked])
	while trace.size()>1 and trace[0][0]<t-1.25: trace.pop_front()
	while prints.size() and prints[0][0]<t-5: prints.pop_front()

func _seek(t):
	var goal=clampi(times.bsearch(t),0,walk.size()-1) if mode==0 else roundi(t*60)
	if mode>=3: goal=59
	if dirty or goal<at:
		_reset()
		var first=maxi(0,times.bsearch(start-2.0)) if mode==0 else 0
		at=first-1
		var neutral=_sample(first)
		if mode>=3:
			var saved=mode
			mode=3
			neutral=_sample(0)
			mode=saved
		for k in 60: _advance(neutral,1.0/60,0,false)
		dirty=false
	while at<goal:
		at+=1
		var dt=times[at]-times[at-1] if mode==0 and at>0 else 1.0/60
		_advance(_sample(at),dt,times[at] if mode==0 else at/60.0)
	now=t
	_display()

func _pose():
	for i in range(1,correction.size()):
		var p=avatar.parents[i]
		var q=sk.get_bone_pose_rotation(i)*correction[i]
		if p>=0: q=correction[p].inverse()*q
		if rig.get_bone_parent(i-1)+1!=p:
			q=rig.get_bone_rest(rig.get_bone_parent(i-1)).basis.orthonormalized().get_rotation_quaternion().inverse()*q
		rig.set_bone_pose_rotation(i-1,q.normalized())
	rig.set_bone_pose_position(goal_ids[5]-1,sk.get_bone_pose_position(goal_ids[5]))

func _material():
	var mat=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo=true
	return mat

func _environment():
	var col=CollisionShape3D.new()
	col.shape=WorldBoundaryShape3D.new()
	ground.add_child(col)
	root.add_child(ground)
	var env=Environment.new()
	env.background_mode=Environment.BG_COLOR
	env.background_color=Color("122134")
	env.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color=Color.WHITE
	env.ambient_light_energy=0.52
	camera.environment=env
	camera.projection=Camera3D.PROJECTION_ORTHOGONAL
	root.add_child(camera)
	for rot in [Vector3(-45,135,0),Vector3(-34,-35,0)]:
		var light=DirectionalLight3D.new()
		root.add_child(light)
		light.rotation_degrees=rot
		light.light_energy=0.44
	var lines=MeshInstance3D.new()
	lines.mesh=ink
	lines.material_override=_material()
	lines.material_override.no_depth_test=true
	lines.material_override.render_priority=5
	stage.add_child(lines)
	var grid=ImmediateMesh.new()
	grid_node.mesh=grid
	root.add_child(grid_node)
	grid.surface_begin(Mesh.PRIMITIVE_LINES,_material())
	for i in range(-80,81):
		grid.surface_set_color(Color("36516a") if i%4==0 else Color("23384d"))
		for a in [-20,20]: grid.surface_add_vertex(Vector3(i*0.25,0,a))
		for a in [-20,20]: grid.surface_add_vertex(Vector3(a,0,i*0.25))
	grid.surface_end()

func _line(a,b,c):
	ink.surface_set_color(c)
	ink.surface_add_vertex(a)
	ink.surface_add_vertex(b)

func _ring(p,r,c,axis,up):
	var a=p+r*axis
	for i in range(1,21):
		var b=p+r*(axis*cos(i*TAU/20)+up*sin(i*TAU/20))
		_line(a,b,c)
		a=b

func _foot(tr,c):
	var p=tr.origin
	p.y=ground.position.y+0.006
	var z=tr.basis.z.slide(Vector3.UP).normalized()
	if z.is_zero_approx(): z=Vector3.FORWARD
	var x=z.cross(Vector3.UP)
	var outline=[Vector2(-.037,-.055),Vector2(.037,-.055),Vector2(.048,.09),Vector2(.022,.14),Vector2(-.035,.13),Vector2(-.049,.07)]
	for i in outline.size():
		var a=outline[i-1]
		var b=outline[i]
		_line(p+x*a.x+z*a.y,p+x*b.x+z*b.y,c)

func _on(key):
	return layers[key].button_pressed if layers.has(key) else key!="Bones"

func _goal_color(i,frame):
	if i in [3,4]: return BLUE if frame[5][i-3] else GOLD
	return BLUE if i<3 and (mode>=3 or (mode==0 and not demo)) else GOLD

func _display():
	var frame=trace.back()
	# Godot accumulates advance() calls until the next render. Skip intermediate
	# seek poses so an eight-second scrub never becomes an eight-second impulse.
	if spring_t!=frame[0]:
		_pose()
		var elapsed=frame[0]-spring_t
		if spring_t<0 or elapsed<0 or elapsed>0.1:
			springs.reset()
			elapsed=1.0/60
		rig.advance(elapsed)
		spring_t=frame[0]
	var goals=frame[1]
	var actual=frame[2]
	var focus=goals[0].lerp(goals[3].lerp(goals[4],0.5),0.33)
	focus.y=0.92 if mode<5 else 0.53
	grid_node.position=Vector3(roundf(focus.x),ground.position.y,roundf(focus.z))
	camera.size=zoom
	camera.position=focus+Vector3(sin(angle)*cos(tilt),sin(tilt),-cos(angle)*cos(tilt))*5
	camera.look_at(focus)
	camera.position+=camera.basis.x*zoom*0.18
	model.visible=_on("Mesh")
	ink.clear_surfaces()
	ink.surface_begin(Mesh.PRIMITIVE_LINES)
	var x=camera.basis.x
	var y=camera.basis.y
	if _on("Trails"):
		for k in range(1,trace.size()):
			for i in 6:
				_line(trace[k-1][1][i],trace[k][1][i],Color("28374a").lerp(_goal_color(i,trace[k]),float(k)/trace.size()))
	if _on("Plants"):
		for entry in prints:
			_foot(entry[1],Color("304459").lerp(AQUA if entry[2]==0 else PINK,1.0-(frame[0]-entry[0])/5.0))
		for i in 2:
			if planted[i]: _foot([place.left_stand,place.right_stand][i],WHITE)
	if _on("Bones"):
		for i in joints:
			_line(sk.global_transform*sk.get_bone_global_pose(i).origin,sk.global_transform*sk.get_bone_global_pose(avatar.parents[i]).origin,WHITE)
	for i in 6:
		if _on("Targets"):
			var c=_goal_color(i,frame)
			_ring(goals[i],.037,c,x,y)
			_line(goals[i]-.02*x,goals[i]+.02*x,c)
			_line(goals[i]-.02*y,goals[i]+.02*y,c)
			_ring(actual[i],.016,AQUA,x,y)
		if _on("Errors"): _line(goals[i],actual[i],PINK)
	# Keep the mesh valid when every overlay is hidden.
	_line(Vector3.ZERO,Vector3.ZERO,WHITE)
	ink.surface_end()
	var state=absi(place.walk_state)
	var phases=["—","—"]
	for i in 2:
		if frame[5][i]: phases[i]="SlimeVR"
		elif state in [2,3,5]: phases[i]=PHASES[frame[3][i]]
		elif planted[i]: phases[i]="Planted"
	var both=frame[5][0] and frame[5][1]
	status.text="%s%s     %s\nL   %s     /     R   %s\nWrist error    %.1f   ·   %.1f cm\nAnkle error   %.1f   ·   %.1f cm" % ["Tracked feet" if both else MODES[state],"  ↗" if not both and place.walk_state<0 else "",("%02d%%"%roundi(place.step_progress*100)) if not both and state in [2,3,5] else "",phases[0],phases[1],goals[1].distance_to(actual[1])*100,goals[2].distance_to(actual[2])*100,goals[3].distance_to(actual[3])*100,goals[4].distance_to(actual[4])*100]
	timeline.set_value_no_signal(now)
	time_label.text="%.2f s   /   %.2f s"%[now,stop] if mode<3 else "Held pose"
	play.text="Pause" if running else "Play"

func _label(parent,caption,color=WHITE,size=16):
	var l=Label.new()
	l.text=caption
	l.add_theme_color_override("font_color",color)
	l.add_theme_font_size_override("font_size",size)
	parent.add_child(l)
	return l

func _button(parent,caption,callback):
	var b=Button.new()
	b.text=caption
	parent.add_child(b)
	b.pressed.connect(callback)
	return b

func _bar(parent):
	var h=HBoxContainer.new()
	parent.add_child(h)
	h.add_theme_constant_override("separation",8)
	return h

func _steering_ui(ui):
	steering_panel=PanelContainer.new()
	ui.add_child(steering_panel)
	steering_panel.position=Vector2(18,122)
	var style=StyleBoxFlat.new()
	style.bg_color=Color("192d41f4")
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	steering_panel.add_theme_stylebox_override("panel",style)
	var box=VBoxContainer.new()
	steering_panel.add_child(box)
	box.custom_minimum_size.x=205
	_label(box,"WALKING   /   LIVE",AQUA,15)
	var specs=[["Speed",-3.5,3.5,0.01],["Azimuth",-90,90,1],["Turn radius",-2,2,0.01],["Arm swing",0,0.32,0.005],["Head bob",0,0.065,0.001]]
	for i in specs.size():
		var k=specs[i]
		var h=_bar(box)
		_label(h,k[0],WHITE,15).size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var readout=_label(h,"",GOLD,15)
		var slider=HSlider.new()
		box.add_child(slider)
		steering_knobs.append(slider)
		slider.min_value=k[1]
		slider.max_value=k[2]
		slider.step=k[3]
		slider.tick_count=3 if i<3 else 0
		slider.value_changed.connect(func(v):
			steering[i]=v
			# Left on the slider means left of the avatar. Godot +yaw turns left.
			if i in [1,2]: steering[i]=-v
			var side="L" if v<0 else "R"
			match i:
				0: readout.text="%.2f m/s"%v
				1: readout.text="Straight" if is_zero_approx(v) else "%d° %s"%[absi(roundi(v)),side]
				2: readout.text="Straight" if is_zero_approx(v) else "%.2f m %s"%[1.0/absf(v),side]
				_: readout.text="%.1f cm"%(v*100)
			if mode==1 and drive_samples.size()>at+1: drive_samples.resize(maxi(0,at+1)))
		slider.set_value_no_signal(steering[i])
		slider.value_changed.emit(slider.value)
	var row=_bar(box)
	_button(row,"Straight",func():
		steering_knobs[1].value=0
		steering_knobs[2].value=0)
	_button(row,"Stop",func(): steering_knobs[0].value=0)
	_button(row,"Reverse",func(): steering_knobs[0].value*=-1)
	_label(box,"Left     ·     centre     ·     right",Color("a2bbce"),14)
	steering_panel.hide()

func _ui():
	var ui=CanvasLayer.new()
	root.add_child(ui)
	# Godot sends the whole drag to the control where it started, including
	# when the cursor leaves a slider or the embedded game is scaled.
	var orbit_surface=Control.new()
	ui.add_child(orbit_surface)
	orbit_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	orbit_surface.gui_input.connect(_input_event)
	var panel=ColorRect.new()
	panel.color=Color("192d41")
	ui.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left=-326
	var scroll=ScrollContainer.new()
	panel.add_child(scroll)
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box=VBoxContainer.new()
	scroll.add_child(box)
	scroll.offset_left=10
	scroll.offset_top=10
	box.custom_minimum_size.x=304
	box.add_theme_constant_override("separation",5)

	selector.add_item("Test-Kun")
	selector.add_item("TaliVali")
	selector.item_selected.connect(_switch_avatar)
	box.add_child(selector)
	status=_label(box,"",WHITE,16)
	var controls=_bar(box)
	_button(controls,"Restore defaults",func():
		values=defaults.duplicate()
		for j in knobs.size(): knobs[j].value=values[TUNING[j][1]]
		dirty=true)
	_button(controls,"Replay",_restart)
	for j in TUNING.size():
		if j in [0,7]: _label(box,"PLACEMENT" if j==0 else "ALL THREE GAITS",GOLD,14)
		var k=TUNING[j]
		var h=_bar(box)
		_label(h,k[0]).size_flags_horizontal=Control.SIZE_EXPAND_FILL
		var reading=_label(h,"",AQUA)
		var knob=HSlider.new()
		knob.min_value=k[2]
		knob.max_value=k[3]
		knob.step=k[4]
		box.add_child(knob)
		knobs.append(knob)
		knob.value_changed.connect(func(v):
			reading.text="%.3f"%v
			values[k[1]]=v
			if k[1]=="floor_height":
				_tune(k[1],v)
				if not running and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
					dirty=true
				else:
					refresh_pose=true
			elif mode==1 and running: _tune(k[1],v)
			elif not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): dirty=true)
		knob.drag_ended.connect(func(changed):
			# On release, rebuild a paused pose at the chosen height so
			# a large floor jump cannot leave a half-finished step frozen.
			if changed and (not running or (mode!=1 and k[1]!="floor_height")): dirty=true)
		knob.set_value_no_signal(values[k[1]])
		reading.text="%.3f"%values[k[1]]
	_steering_ui(ui)
	var top=VBoxContainer.new()
	ui.add_child(top)
	top.position=Vector2(20,14)
	var source=_bar(top)
	for n in ["Replay  /  Turn and reverse","Test  /  Walking","Test  /  Sway"]:
		menu.add_item(n)
	source.add_child(menu)
	menu.item_selected.connect(_select)
	picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE
	picker.access=FileDialog.ACCESS_FILESYSTEM
	picker.filters=PackedStringArray(["*.xrhlog ; SteamVR walk","*.json ; Quest floor captures"])
	ui.add_child(picker)
	picker.file_selected.connect(_open_file)
	_button(source,"Open…",func(): picker.popup_centered_ratio(0.7))
	for pair in [["Front",0.0],["Side",PI/2],["Above",-1.0]]:
		_button(source,pair[0],func():
			angle=maxf(pair[1],0)
			tilt=1.53 if pair[1]<0 else 0.12)
	for side in 2:
		var toggle=CheckBox.new()
		toggle.text=["SlimeVR L","SlimeVR R"][side]
		toggle.tooltip_text="Use the recorded ankle when available. Missing samples use RenIK."
		toggle.toggled.connect(func(_on): refresh_pose=true)
		source.add_child(toggle)
		ankle_buttons.append(toggle)
	var checks=_bar(top)
	for name in ["Mesh","Bones","Targets","Plants","Trails","Errors"]:
		var c=CheckButton.new()
		c.text=name
		c.button_pressed=name!="Bones"
		layers[name]=c
		checks.add_child(c)
	spring_switch.text="Springs"
	spring_switch.button_pressed=true
	checks.add_child(spring_switch)
	spring_switch.toggled.connect(func(v):
		springs.active=v
		springs.reset()
		rig.advance(0.0))
	var legend=_bar(top)
	_label(legend,"●  Tracking",BLUE)
	_label(legend,"●  Generated",GOLD)
	_label(legend,"●  Solved",AQUA)
	_label(legend,"—  Error",PINK)
	_label(legend,"    White outline = planted",WHITE,14)
	var bottom=VBoxContainer.new()
	ui.add_child(bottom)
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left=20
	bottom.offset_right=-350
	bottom.offset_top=-102
	var row=_bar(bottom)
	play=_button(row,"Pause",func(): running=not running)
	_button(row,"◀",func(): _step(-1))
	_button(row,"▶",func(): _step(1))
	for v in [0.25,0.5,1.0]:
		_button(row,str(v)+"×",func(): rate=v)
	_button(row,"Full walk",func():
		menu.select(0)
		_select(0)
		start=0.0
		now=start
		stop=times[-1]
		timeline.min_value=start
		timeline.max_value=stop)
	_button(row,"8 s loop",func():
		if mode==0 and times[-1]>=8:
			start=clampf(now-2,0,times[-1]-8)
			stop=start+8
			timeline.min_value=start
			timeline.max_value=stop
			dirty=true)
	time_label=_label(row,"")
	bottom.add_child(timeline)
	timeline.step=0.001
	timeline.min_value=start
	timeline.max_value=stop
	timeline.value_changed.connect(func(v):
		running=false
		paused_at=v)
	_label(bottom,"Drag to orbit    ·    Wheel to zoom    ·    Space to pause    ·    ← → step    ·    Walking controls update as you drag",Color("a2bbce"),14)

func _select(n):
	menu.select(n)
	mode=n
	for side in 2:
		ankle_buttons[side].visible=mode==0 and not demo and ankle_baselines[side]!=null
	steering_panel.visible=mode==1
	drive_samples.clear()
	start=0.0
	stop=times[-1] if n==0 else 8.0
	timeline.min_value=start
	timeline.max_value=stop
	timeline.editable=n<3
	play.disabled=n>=3
	_restart()

func _restart():
	drive_samples.clear()
	dirty=true
	paused_at=-1.0
	now=start
	running=mode<3

func _step(direction):
	if mode>=3: return
	running=false
	paused_at=clampf(times[clampi(at+direction,0,times.size()-1)] if mode==0 else now+direction/60.0,start,stop)

func _unhandled_key_input(e):
	if e is InputEventKey and e.pressed:
		if e.keycode==KEY_SPACE and mode<3:
			running=not running
			root.set_input_as_handled()
		if e.keycode in [KEY_LEFT,KEY_RIGHT]:
			_step(1 if e.keycode==KEY_RIGHT else -1)
			root.set_input_as_handled()

func _input_event(e):
	if e is InputEventMouseMotion and e.button_mask&MOUSE_BUTTON_MASK_LEFT:
		angle+=e.relative.x*0.008
		tilt=clampf(tilt+e.relative.y*0.008,-0.3,1.555)
	if e is InputEventMouseButton and e.pressed:
		if e.button_index==MOUSE_BUTTON_WHEEL_UP: zoom=maxf(0.55,zoom*0.9)
		if e.button_index==MOUSE_BUTTON_WHEEL_DOWN: zoom=minf(6,zoom/0.9)

func _refresh_current_pose():
	# Reuse the current input without advancing replay or steering.
	if trace.is_empty(): return
	var stamp=trace.pop_back()[0]
	spring_t=-1.0
	_advance(current_row,1.0/60,stamp)
	_display()

func _process(delta):
	if not ready_to_step: return
	if paused_at>=0 and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		var requested=paused_at
		paused_at=-1
		_seek(requested)
	elif dirty: _seek(now)
	elif refresh_pose and not running: _refresh_current_pose()
	elif running:
		var t=now+minf(delta,0.1)*rate
		if mode==1 and t>stop:
			stop+=8.0
			timeline.max_value=stop
		_seek(t if t<=stop else start)
	elif paused_at<0: _display()
	refresh_pose=false


func _demo():
	var pos=Vector3.ZERO
	var yaw=0.0
	var previous_scale=scale_factor
	scale_factor=1.0
	for i in 481:
		var t=i/60.0
		var speed=1.3 if t<4 else (-0.95 if t<7 else 0.0)
		if t>1.5 and t<4: yaw+=0.85/60
		var facing=Basis(Vector3.UP,yaw)
		pos+=facing*Vector3.FORWARD*speed/60
		var swing=0.14*sin(t*TAU)*speed
		walk.append([t,_desktop_targets(pos,facing,swing,0.016*cos(2*t*TAU)*absf(speed))])
		times.append(t)
	scale_factor=previous_scale

func _open_file(path):
	if path.get_extension().to_lower()=="xrhlog":
		var frames=_october(path)
		if frames.size()<2: return _invalid_file()
		var stamps=PackedFloat64Array()
		for frame in frames:
			if stamps.size() and frame[0]<=stamps[-1]: return _invalid_file()
			stamps.append(frame[0])
		ankle_baselines=[null,null]
		for side in 2:
			ankle_buttons[side].button_pressed=false
			for frame in frames:
				if frame[1][side+3]!=null:
					ankle_baselines[side]=frame[1][side+3].origin.y
					break
		walk=frames
		times=stamps
		demo=false
		menu.set_item_text(0,"Replay  /  SteamVR")
		_select(0)
	else:
		var data=JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data is Dictionary or not data.get("captures") is Array or data.captures.is_empty(): return _invalid_file()
		for item in data.captures:
			if not item is Dictionary or not item.has("pose_id"): return _invalid_file()
			var bones=item.get("godot_xrbody_joints")
			if not bones is Array or bones.size()<50: return _invalid_file()
			for i in [6,22,49]:
				if not bones[i] is Dictionary or not bones[i].get("transform") is Dictionary: return _invalid_file()
				for key in ["origin","basis_x","basis_y","basis_z"]:
					var xyz=bones[i].transform.get(key)
					if not xyz is Array or xyz.size()!=3: return _invalid_file()
		floor_poses=data.captures
		while menu.item_count>3: menu.remove_item(3)
		for p in floor_poses: menu.add_item("Quest  /  "+str(p.pose_id).capitalize())
		_select(3)

func _invalid_file():
	var alert=AcceptDialog.new()
	add_child(alert)
	alert.dialog_text="Expected a SteamVR walk (.xrhlog) or Quest floor capture (.json)."
	alert.close_requested.connect(alert.queue_free)
	alert.confirmed.connect(alert.queue_free)
	alert.popup_centered()

func _skin_error():
	var worst=0.0
	for id in goal_ids:
		var skin=rig.global_transform*rig.get_bone_global_pose(id-1).origin
		var solved=sk.global_transform*sk.get_bone_global_pose(id).origin
		worst=maxf(worst,skin.distance_to(solved))
	return worst

func _check_foot_flags():
	# Exercise both mixed cases even when no recording is supplied.
	var placement=Placement.new()
	placement.target_foot_is_valid=true
	placement.target_left_foot.origin.x=1.0
	placement.target_right_foot.origin.x=2.0
	for left in [false,true]:
		for right in [false,true]:
			placement.enable_left_foot_placement=left
			placement.enable_right_foot_placement=right
			placement.interpolated_left_foot=Transform3D.IDENTITY
			placement.interpolated_right_foot=Transform3D.IDENTITY
			placement.interpolate_transforms(1.0)
			if placement.interpolated_left_foot.origin.x!=(1.0 if left else 0.0) or placement.interpolated_right_foot.origin.x!=(2.0 if right else 0.0):
				placement.free()
				return false
	placement.free()
	return true

func _check_floor():
	_select(1)
	var speed=steering[0]
	steering[0]=0.0
	_seek(1.5)
	var head=targets[0].global_position
	var ankle=targets[3].global_position.y
	var knee=sk.find_bone("LeftLowerLeg")
	var before=sk.get_bone_pose_rotation(knee)
	running=false
	knobs[6].value=0.2
	_seek(now)
	assert(is_equal_approx(grid_node.position.y,0.2))
	assert(head.is_equal_approx(targets[0].global_position))
	assert(absf(targets[3].global_position.y-ankle-0.2)<0.01)
	assert(before.angle_to(sk.get_bone_pose_rotation(knee))>0.2)
	knobs[6].value=0.0
	steering[0]=speed
	print("Raised floor by 20 cm with fixed head and bending knee")
	return true

func _check_walk():
	var worst=0.0
	var counts=[0,0,0,0]
	var switches=[0,1,3,2,0,2,3,1]
	var peak_error=[0.0,0.0,0.0,0.0]
	for i in walk.size():
		# Switch one side at a time without resetting placement or seeking back.
		var mask=switches[floori(i/90.0)%switches.size()]
		for side in 2:
			ankle_buttons[side].button_pressed=bool(mask & (1<<side))
		var frame=walk[i]
		_seek(frame[0])
		var active=0
		for side in 2:
			var id=3+side
			var sample=frame[1][id]
			var tracked=bool(mask & (1<<side)) and sample!=null
			var expected=[place.target_left_foot,place.target_right_foot][side]
			if tracked:
				active|=1<<side
				expected=_ankle_goal(sample,side)
				assert(not planted[side])
			var actual=targets[id].global_transform
			assert(actual.origin.distance_to(expected.origin)<0.0001)
			assert(actual.basis.get_rotation_quaternion().angle_to(expected.basis.get_rotation_quaternion())<0.002)
		counts[active]+=1
		for id in [3,4]:
			peak_error[active]=maxf(peak_error[active],trace.back()[1][id].distance_to(trace.back()[2][id]))
		worst=maxf(worst,_skin_error())
	for button in ankle_buttons: button.button_pressed=false
	print("Walk frames ",walk.size()," max skin mismatch (mm) ",worst*1000)
	print("None / left / right / both tracked frames ",counts," peak ankle error (m) ",peak_error)
	assert(worst<0.001)
	return true

func _check():
	if not _check_foot_flags():
		push_error("Foot placement flags did not control the corresponding outputs independently")
		get_tree().quit(1)
		return
	var synthetic=walk
	var synthetic_times=times
	for index in [0,1]:
		walk=synthetic
		times=synthetic_times
		demo=true
		_switch_avatar(index)
		if not _check_floor():
			get_tree().quit(1)
			return
		for m in [1,2,0]:
			_select(m)
			_seek(3.0)
			assert(not trace.is_empty())
			var first=trace.back()[2]
			_seek(6.0)
			_seek(3.0)
			for i in 6:
				assert(first[i].is_finite() and first[i].distance_to(trace.back()[2][i])<0.001)
			print("Rig ",index," mode ",m,"  ",status.text.replace("\n","  "))
		for file in OS.get_cmdline_user_args():
			if file=="--check": continue
			assert(FileAccess.file_exists(file),file)
			_open_file(file)
			if file.ends_with(".json"):
				assert(mode==3)
				for n in floor_poses.size():
					_select(3+n)
					_seek(0)
					assert(trace.back()[2][0].is_finite())
					print(floor_poses[n].pose_id," skin mm ",_skin_error()*1000," ",status.text.replace("\n","  "))
				print("Floor poses ",floor_poses.size())
			else:
				assert(not demo)
				if not _check_walk():
					get_tree().quit(1)
					return
	print("Workbench checks passed")
	get_tree().quit()
