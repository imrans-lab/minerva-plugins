extends Node

const MsWaterBones = preload("ms_water_bones.gd")
## One piece of her clothing as simulated cloth: a sleeve, or a hanging end of her sash.
##
## The part from the model is swapped for a soft body made from the same mesh. Some of its points
## are pinned (a seam along her arm, the knot of her sash): MsWaterBody puts those where her bones
## carry them in every physics step, once her pose for that step is set. Which bones carry a pinned
## point is the part's owner's choice (see LOOSE and the constants beside it).
## Everything else is left to the cloth simulation, which also keeps it out of the shapes in
## MsWaterBody's cloth colliders. The outline is a second material pass, because a simulated mesh
## cannot share the bone-driven outline shell; it reads the same line marks from the mesh as the shell
## was grown by (see shaders/line.gdshaderinc), so it is the same line.
##
## In the model every vertex is weighted to bones of two kinds: those that carry it rigidly (her arm,
## her spine) and those of the loose chains the part hangs on when it is not simulated. A pinned point
## is carried by its rigid bones alone, or by one bone the part's owner names for it.

## What holds a point of the cloth, as the rule given to a new cloth answers for each vertex: nothing
## (it is left to the simulation), the rigid bones it is skinned to, the one of those bones that has
## most of its weight, or the one bone whose index is given.
##
## Skinning to several bones puts a point between the places each bone would carry it to. At a joint
## bent double that is in the middle of the joint, wherever the point was built. So a held point
## that must stay on its own side of a limb is held by one bone.
const BY_MAIN_BONE: int = -3
const LOOSE: int = -2
const AS_SKINNED: int = -1
const OUTLINE: Shader = preload("../shaders/cloth_outline.gdshader")

var cloth: SoftBody3D

var _bones: MsWaterBones
var _skeleton: Skeleton3D
var _pinned: PackedInt32Array = []
var _rest: PackedVector3Array = []
## For each pinned point, the bind indices and weights that carry it (four of each).
var _binds: PackedInt32Array = []
var _weights: PackedFloat32Array = []
var _bind_bones: PackedInt32Array = []
var _bind_poses: Array[Transform3D] = []
## For each pinned point, the one bone that carries it alone, or AS_SKINNED; and every bone that carries a point alone.
var _holders: PackedInt32Array = []
var _holder_bones: PackedInt32Array = []
## Every vertex of the part as built, with its bind slots and weights over all its bones (see skinned_places).
var _built: PackedVector3Array = []
var _all_binds: PackedInt32Array = []
var _all_weights: PackedFloat32Array = []
var _per_vertex: int = 0


## `loose_mark` is what the names of the part's loose chain bones contain. `held_by` is asked of every
## vertex, with where it is as built and how much of its weight is on rigid bones, and says what holds
## it: LOOSE, AS_SKINNED, BY_MAIN_BONE, or a bone that carries it alone (cloth sewn to another
## garment rides what that garment rides, whatever the part's own skinning says). With `main_mark`
## given, BY_MAIN_BONE chooses only among the rigid bones whose names contain it.
## A thin flat part should go without an outline (`outlined` false): its two faces pass through each
## other as it folds, and the outline of the one behind then shows through the one in front as dark patches.
##
## A part with an open edge (the cuff of a sleeve) can be tethered: with `tether_bone` given, every
## point on the open edge is tied by a thread to one point, `tether_at` (given where it is as built),
## which that bone carries. The threads are part of the cloth as it is simulated and are not drawn.
func _init(
	body_bones: MsWaterBones, part: MeshInstance3D, outline_shell: MeshInstance3D, loose_mark: String, held_by: Callable, outlined: bool = true,
	main_mark: String = "", tether_bone: int = -1, tether_at: Vector3 = Vector3.ZERO,
) -> void:
	_bones = body_bones
	_skeleton = body_bones.skeleton
	var skeleton: Skeleton3D = _skeleton
	name = String(part.name) + "Cloth"
	var arrays: Array = part.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var per_vertex: int = floori(float(bones.size()) / vertices.size())
	_built = vertices
	_all_binds = bones
	_all_weights = weights
	_per_vertex = per_vertex
	for bind: int in part.skin.get_bind_count():
		var bone: int = part.skin.get_bind_bone(bind)
		_bind_bones.append(bone if bone >= 0 else skeleton.find_bone(part.skin.get_bind_name(bind)))
		_bind_poses.append(part.skin.get_bind_pose(bind))
	# How much of each vertex's weight is on rigid bones, and what the rule says holds it.
	var held: PackedFloat32Array = []
	var holder: PackedInt32Array = []
	held.resize(vertices.size())
	holder.resize(vertices.size())
	for vertex: int in vertices.size():
		for slot: int in per_vertex:
			if not skeleton.get_bone_name(_bind_bones[bones[vertex * per_vertex + slot]]).contains(loose_mark):
				held[vertex] += weights[vertex * per_vertex + slot]
		holder[vertex] = held_by.call(vertices[vertex], held[vertex]) if held[vertex] > 0.0 else LOOSE
	# A loose point walled in by pinned ones has nowhere it can be at ease: its threads to them pull it
	# one way and another as the pinned points move, and it jumps between two places for ever. So any
	# point whose neighbours are all pinned is pinned too. Vertices at the same place are one point of cloth.
	var point_of: PackedInt32Array = []
	var points: Dictionary[Vector3i, int] = {}
	for vertex: int in vertices.size():
		var key: Vector3i = Vector3i((vertices[vertex] * 10000.0).round())
		if not points.has(key):
			points[key] = points.size()
		point_of.append(points[key])
	var point_pinned: PackedByteArray = []
	point_pinned.resize(points.size())
	for vertex: int in vertices.size():
		if holder[vertex] != LOOSE:
			point_pinned[point_of[vertex]] = 1
	var neighbours: Array[Dictionary] = []
	neighbours.resize(points.size())
	for i: int in points.size():
		neighbours[i] = {}
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for corner: int in indices.size():
		var here: int = point_of[indices[corner]]
		var next: int = point_of[indices[corner - corner % 3 + (corner % 3 + 1) % 3]]
		neighbours[here][next] = true
		neighbours[next][here] = true
	var walled_in: bool = true
	while walled_in:
		walled_in = false
		for vertex: int in vertices.size():
			var point: int = point_of[vertex]
			if point_pinned[point] == 1 or held[vertex] <= 0.0:
				continue
			var free_beside: bool = false
			for beside: int in neighbours[point]:
				free_beside = free_beside or point_pinned[beside] == 0
			if not free_beside:
				point_pinned[point] = 1
				walled_in = true
	for vertex: int in vertices.size():
		if point_pinned[point_of[vertex]] == 0 or held[vertex] <= 0.0:
			continue
		_pinned.append(vertex)
		_rest.append(vertices[vertex])
		# A point pinned only because every point round it is, or one with no bone of the kind asked for, is held as skinned.
		var one_bone: int = maxi(holder[vertex], AS_SKINNED)
		if holder[vertex] == BY_MAIN_BONE:
			var most: float = 0.0
			for slot: int in per_vertex:
				var bone: int = _bind_bones[bones[vertex * per_vertex + slot]]
				var bone_name: String = skeleton.get_bone_name(bone)
				if weights[vertex * per_vertex + slot] > most and not bone_name.contains(loose_mark) and (main_mark.is_empty() or bone_name.contains(main_mark)):
					most = weights[vertex * per_vertex + slot]
					one_bone = bone
		_holders.append(one_bone)
		if one_bone >= 0 and not _holder_bones.has(one_bone):
			_holder_bones.append(one_bone)
		for slot: int in 4:
			_binds.append(bones[vertex * per_vertex + slot] if slot < per_vertex else 0)
			_weights.append(weights[vertex * per_vertex + slot] / held[vertex] if slot < per_vertex and not skeleton.get_bone_name(_bind_bones[bones[vertex * per_vertex + slot]]).contains(loose_mark) else 0.0)

	cloth = SoftBody3D.new()
	cloth.name = "Cloth"
	cloth.collision_layer = 0
	cloth.mesh = part.mesh
	if tether_bone >= 0:
		# The point the threads run to is one more point of the cloth, after all the part's own.
		_pinned.append(vertices.size())
		cloth.mesh = _tethered(arrays, point_of, tether_at)
		_rest.append(tether_at)
		_holders.append(tether_bone)
		if not _holder_bones.has(tether_bone):
			_holder_bones.append(tether_bone)
		_binds.append_array([0, 0, 0, 0])
		_weights.append_array([0.0, 0.0, 0.0, 0.0])
	var material: ShaderMaterial = (part.get_surface_override_material(0) as ShaderMaterial).duplicate() as ShaderMaterial
	var outline: ShaderMaterial = ShaderMaterial.new()
	outline.shader = OUTLINE
	# Only a tethered mesh has marks for faces that are not to be drawn (see _tethered).
	material.set_shader_parameter(&"tethered", tether_bone >= 0)
	outline.set_shader_parameter(&"tethered", tether_bone >= 0)
	if outlined:
		material.next_pass = outline
	cloth.set_surface_override_material(0, material)
	cloth.simulation_precision = 10
	# Weight here is softness, not heaviness: cloth falls at the same speed whatever it weighs, but the
	# lighter it is the more rigidly its threads hold their lengths. Very light cloth is so rigid that,
	# at short physics steps, a few points chatter against each other for as long as she stands still.
	cloth.total_mass = 3.0
	cloth.linear_stiffness = 0.85
	# Cloth in air: a swing dies away in about a second. Lightly damped, every knock rings on for
	# many seconds; heavily damped, the cloth moves as if it were card.
	cloth.damping_coefficient = 1.2
	cloth.drag_coefficient = 0.03
	cloth.pressure_coefficient = 0.0
	add_child(cloth)
	part.visible = false
	outline_shell.visible = false


## The part's mesh with threads added from every point on its open edge to one more point, the
## last, at `tether_at`. A thread is a face between a stretch of the edge and that point, and each
## is added twice, facing both ways. The physics makes every vertex's normal afresh each frame from
## all the faces round it, drawn or not; one-sided thread faces turned the normals along the edge by
## up to 33 degrees, and with them its shading and outline. Two faces back to back cancel. The
## added faces are marked by the second set of texture coordinates (1 at the new point, 0
## everywhere else) so that the shaders can leave them undrawn.
static func _tethered(arrays: Array, point_of: PackedInt32Array, tether_at: Vector3) -> ArrayMesh:
	var built_vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var vertices: PackedVector3Array = built_vertices.duplicate()
	var built_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var normals: PackedVector3Array = built_normals.duplicate()
	var built_uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var uvs: PackedVector2Array = built_uvs.duplicate()
	# A mesh built without line marks draws a full, unbroken line: white, as the line shader reads it.
	var line_marks: PackedColorArray = []
	if arrays[Mesh.ARRAY_COLOR] == null:
		line_marks.resize(vertices.size())
		line_marks.fill(Color.WHITE)
	else:
		var colours: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		line_marks = colours.duplicate()
	var built_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var indices: PackedInt32Array = built_indices.duplicate()
	# An edge of the cloth is open if only one triangle has it.
	var triangles_on: Dictionary[Vector2i, int] = {}
	var corners_of: Dictionary[Vector2i, Vector2i] = {}
	for corner: int in indices.size():
		var here: int = indices[corner]
		var next: int = indices[corner - corner % 3 + (corner % 3 + 1) % 3]
		var edge: Vector2i = Vector2i(mini(point_of[here], point_of[next]), maxi(point_of[here], point_of[next]))
		triangles_on[edge] = triangles_on.get(edge, 0) + 1
		corners_of[edge] = Vector2i(here, next)
	var marks: PackedVector2Array = []
	marks.resize(vertices.size())
	var tether: int = vertices.size()
	vertices.append(tether_at)
	normals.append(Vector3.UP)
	uvs.append(Vector2.ZERO)
	line_marks.append(Color.WHITE)
	marks.append(Vector2(1.0, 0.0))
	for edge: Vector2i in triangles_on:
		if triangles_on[edge] == 1:
			indices.append_array([corners_of[edge].x, corners_of[edge].y, tether])
			indices.append_array([corners_of[edge].y, corners_of[edge].x, tether])
	var with_threads: Array = []
	with_threads.resize(Mesh.ARRAY_MAX)
	with_threads[Mesh.ARRAY_VERTEX] = vertices
	with_threads[Mesh.ARRAY_NORMAL] = normals
	with_threads[Mesh.ARRAY_TEX_UV] = uvs
	with_threads[Mesh.ARRAY_COLOR] = line_marks
	with_threads[Mesh.ARRAY_TEX_UV2] = marks
	with_threads[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, with_threads)
	return mesh


func _ready() -> void:
	for vertex: int in _pinned:
		cloth.set_point_pinned(vertex, true)
	carry_pinned()


## Puts every pinned point where her bones carry it now.
func carry_pinned() -> void:
	var carried: Array[Transform3D] = _carried()
	var to_world: Transform3D = _skeleton.global_transform
	var held: Dictionary[int, Transform3D] = {}
	for bone: int in _holder_bones:
		held[bone] = to_world * _bones.moved(bone)
	var body: RID = cloth.get_physics_rid()
	for i: int in _pinned.size():
		var place: Vector3 = Vector3.ZERO
		if _holders[i] >= 0:
			place = held[_holders[i]] * _rest[i]
		else:
			for slot: int in 4:
				var weight: float = _weights[i * 4 + slot]
				if weight > 0.0:
					place += carried[_binds[i * 4 + slot]] * _rest[i] * weight
		PhysicsServer3D.soft_body_move_point(body, _pinned[i], place)


## Where skinning puts each of `vertices` now, in world space, by all the bones it is weighted to, its
## loose chains' too: where the part would be if it hung on her bones and was not simulated.
func skinned_places(vertices: PackedInt32Array) -> PackedVector3Array:
	var carried: Array[Transform3D] = _carried()
	var places: PackedVector3Array = []
	places.resize(vertices.size())
	for i: int in vertices.size():
		var vertex: int = vertices[i]
		for slot: int in _per_vertex:
			var weight: float = _all_weights[vertex * _per_vertex + slot]
			if weight > 0.0:
				places[i] += carried[_all_binds[vertex * _per_vertex + slot]] * _built[vertex] * weight
	return places


## Where each of `vertices` of the cloth is now, in the skeleton's own space.
func places_of(vertices: PackedInt32Array) -> PackedVector3Array:
	var from_world: Transform3D = _skeleton.global_transform.affine_inverse()
	var body: RID = cloth.get_physics_rid()
	var places: PackedVector3Array = []
	for vertex: int in vertices:
		places.append(from_world * PhysicsServer3D.soft_body_get_point_global_position(body, vertex))
	return places


## Where each bind of the part's skin carries what is bound to it now, in world space.
func _carried() -> Array[Transform3D]:
	var carried: Array[Transform3D] = []
	var to_world: Transform3D = _skeleton.global_transform
	for bind: int in _bind_bones.size():
		carried.append(to_world * _skeleton.get_bone_global_pose(_bind_bones[bind]) * _bind_poses[bind])
	return carried


## The vertices that are pinned to her arm; every other vertex is left to the simulation.
func pinned_points() -> PackedInt32Array:
	return _pinned


## Where every vertex of the cloth is now, in the skeleton's own space, for the clip report.
func vertex_places() -> PackedVector3Array:
	var from_world: Transform3D = _skeleton.global_transform.affine_inverse()
	var body: RID = cloth.get_physics_rid()
	var vertices: PackedVector3Array = cloth.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var count: int = vertices.size()
	var places: PackedVector3Array = []
	places.resize(count)
	for vertex: int in count:
		places[vertex] = from_world * PhysicsServer3D.soft_body_get_point_global_position(body, vertex)
	return places
