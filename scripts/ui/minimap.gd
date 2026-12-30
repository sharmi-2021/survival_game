class_name Minimap
extends Control
## Round map in the corner. Up is where the camera looks. Shows water, animals,
## supplies, chests, fires and the goal, so there is always something to walk to.

const RADIUS := 72.0
const RANGE := 62.0                 ## Metres from the middle to the edge.
const PIXELS := 256                 ## Size of the ground picture.
const CORNERS := 40
const WATER := Color("4a93b5")
const TREE: Array[Array] = [           ## One tree, lit from the top left.
	[Vector2i(0, 0), Color("2f4a24")], [Vector2i(-1, 0), Color("456a30")], [Vector2i(0, -1), Color("456a30")],
	[Vector2i(1, 0), Color("22381b")], [Vector2i(0, 1), Color("22381b")],
]
const ANIMAL := {"rabbit": Color("f2e2c4"), "deer": Color("ffb25e"), "boar": Color("ff7d4a"), "wolf": Color("ff4d43")}

const ENEMY := Color("ff2e2e")

var goal := Vector3.INF
var way := Vector3.INF               ## The chosen destination.

var _survivor: Survivor
var picture: ImageTexture             ## The ground, also used by the big map.
var _wait := 0
var _loot: Array[Interactable] = []


func _init() -> void:
	custom_minimum_size = Vector2.ONE * RADIUS * 2.0
	size = custom_minimum_size
	mouse_filter = MOUSE_FILTER_IGNORE


## Coroutine: draws the ground picture in small steps, so no frame gets slow.
func follow(survivor: Survivor) -> void:
	_survivor = survivor
	var terrain := survivor.world.terrain
	var image := Image.create(PIXELS, PIXELS, false, Image.FORMAT_RGB8)
	var step := (ForestTerrain.HALF * 2.0) / PIXELS
	var started := Time.get_ticks_usec()
	for y in PIXELS:
		for x in PIXELS:
			var at := Vector2(x + 0.5 - PIXELS * 0.5, y + 0.5 - PIXELS * 0.5) * step
			var shore := terrain.shore_distance(at.x, at.y)
			var color := WATER.darkened(clampf(-shore * 0.04, 0.0, 0.3))
			if shore > -step * 0.5:
				var height := terrain.height_at(at.x, at.y)
				var slope := height - terrain.height_at(at.x - 2.0, at.y - 2.0)
				var land := Color("6b6644").lerp(Color("5c7038"), terrain.grass_amount(at.x, at.y))
				land = land.lerp(Color("b3a57a"), 1.0 - smoothstep(0.5, 3.5, shore))
				land = land.lerp(Color("8d8b7c"), smoothstep(14.0, 34.0, height))
				land = land.lightened(clampf(slope * 0.12, 0.0, 0.3)).darkened(clampf(-slope * 0.14, 0.0, 0.4))
				land = land.lerp(Color("dfe6ea").darkened(clampf(-slope * 0.14, 0.0, 0.4)), float(Campaign.info()["snow"]) * 0.8)
				color = color.lerp(land, clampf(shore / step + 0.5, 0.0, 1.0))
			image.set_pixel(x, y, color)
		if Time.get_ticks_usec() - started > maxi(3000, int(get_process_delta_time() * 250000.0)):
			await get_tree().process_frame
			started = Time.get_ticks_usec()
	for tree in survivor.world.vegetation.tree_positions:
		var middle := Vector2i(roundi(tree.x / step + PIXELS * 0.5), roundi(tree.z / step + PIXELS * 0.5))
		for spot: Array in TREE:
			var pixel: Vector2i = middle + spot[0]
			if pixel.x >= 0 and pixel.y >= 0 and pixel.x < PIXELS and pixel.y < PIXELS:
				image.set_pixelv(pixel, image.get_pixelv(pixel).lerp(spot[1], 0.75))
	picture = ImageTexture.create_from_image(image)


func _process(_delta: float) -> void:
	_wait -= 1
	if _survivor and _wait <= 0 and is_visible_in_tree():
		_wait = 3
		_loot = _survivor.world.loot_near(_survivor.body.global_position, RANGE)
		queue_redraw()


## From the world to the map, in pixels from the middle.
func to_map(at: Vector3) -> Vector2:
	var body := _survivor.body
	var away := at - body.global_position
	return Vector2(away.x, away.z).rotated(body.camera_rig.yaw) * RADIUS / RANGE


func _draw() -> void:
	if _survivor == null:
		return
	var middle := Vector2.ONE * RADIUS
	var circle := PackedVector2Array()
	var uvs := PackedVector2Array()
	var here := Vector2(_survivor.body.global_position.x, _survivor.body.global_position.z)
	for i in CORNERS:
		var spot := Vector2.from_angle(i * TAU / CORNERS)
		circle.append(middle + spot * RADIUS)
		uvs.append((here + spot.rotated(-_survivor.body.camera_rig.yaw) * RANGE) / (ForestTerrain.HALF * 2.0) + Vector2(0.5, 0.5))
	draw_circle(middle, RADIUS + 3.0, Color(0, 0, 0, 0.45))
	if picture:
		draw_polygon(circle, PackedColorArray([Color(1, 1, 1, 0.92)]), uvs, picture)
	draw_arc(middle, RADIUS, 0.0, TAU, 56, Color(UiKit.BONE, 0.75), 2.0, true)

	for thing in _loot:
		var at := to_map(thing.position)
		if thing.active and at.length() < RADIUS - 4.0:
			_square(middle + at, 3.2, Color("ffe27a"))
	for chest in _survivor.world.chests:
		var at := to_map(chest.global_position)
		if at.length() < RADIUS - 4.0 and not chest.content.is_empty():
			_square(middle + at, 4.2, Color("d79a54"))
	for drop in _survivor.world.falling_drops():
		_dot(middle + to_map(drop).limit_length(RADIUS - 7.0), 5.0, Color("ffd34d"))
	for fire in _survivor.world.campfires:
		var at := to_map(fire.global_position)
		if fire.is_burning() and at.length() < RADIUS - 4.0:
			_dot(middle + at, 4.5, UiKit.EMBER)
	var nearest := _survivor.world.wildlife.nearest(_survivor.body.global_position)
	for animal in _survivor.world.wildlife.animals:
		if animal.is_dead():
			continue
		var at := to_map(animal.global_position)
		if at.length() < RADIUS - 5.0:
			_dot(middle + at, 4.6, ANIMAL[animal.kind])
		elif nearest["animal"] == animal:           # an arrow on the edge
			_arrow(middle + at.normalized() * (RADIUS - 6.0), at.angle(), ANIMAL[animal.kind])
	for outpost in _survivor.world.outposts:
		var at := to_map(outpost)
		if at.length() < RADIUS - 6.0:
			draw_skull(self, middle + at, 6.0)
	for enemy in _survivor.world.enemies.enemies:
		if enemy.is_fighting():                       # they give themselves away
			_dot(middle + to_map(enemy.global_position).limit_length(RADIUS - 6.0), 4.6, ENEMY)
	for id: int in Net.sync.remotes:
		_dot(middle + to_map(Net.sync.remotes[id].global_position).limit_length(RADIUS - 6.0), 5.4, Net.color_of(id))
	if way != Vector3.INF:
		var at := to_map(way).limit_length(RADIUS - 7.0)
		draw_dashed_line(middle, middle + at, SurvivalHud.WAY, 2.0, 6.0)
		_dot(middle + at, 5.5, SurvivalHud.WAY)
	elif goal != Vector3.INF:
		var at := to_map(goal).limit_length(RADIUS - 7.0)
		draw_dashed_line(middle, middle + at, UiKit.EMBER, 2.0, 6.0)
		draw_colored_polygon(_diamond(middle + at, 10.0), Color(0, 0, 0, 0.8))
		draw_colored_polygon(_diamond(middle + at, 7.5), UiKit.EMBER)
	var ahead := Vector2.UP.rotated(-_survivor.body.visual.rotation.y + _survivor.body.camera_rig.yaw)
	_arrow(middle, ahead.angle(), Color.WHITE, 1.5)
	if GameSettings.use_touch_controls():           # a tap opens the big map
		var font := UiKit.body_font()
		draw_string_outline(font, middle + Vector2(-14, RADIUS - 9), "MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, Color(0, 0, 0, 0.85))
		draw_string(font, middle + Vector2(-14, RADIUS - 9), "MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiKit.BONE)
	var north := Vector2.UP.rotated(_survivor.body.camera_rig.yaw) * (RADIUS - 1.0) + middle
	draw_circle(north, 8.0, Color(0, 0, 0, 0.75))
	draw_string(UiKit.title_font(), north + Vector2(-4.0, 5.0), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiKit.BONE)


static func draw_skull(on: CanvasItem, at: Vector2, half: float) -> void:
	on.draw_circle(at, half * 1.45, Color(0.45, 0.05, 0.04, 0.9))
	on.draw_circle(at + Vector2(0, -half * 0.2), half * 0.8, UiKit.BONE)
	on.draw_rect(Rect2(at + Vector2(-half * 0.42, half * 0.3), Vector2(half * 0.84, half * 0.6)), UiKit.BONE)
	for side: float in [-1.0, 1.0]:
		on.draw_circle(at + Vector2(side * half * 0.33, -half * 0.12), half * 0.23, Color(0.2, 0.02, 0.02))


func _dot(at: Vector2, radius: float, color: Color) -> void:
	draw_circle(at, radius + 1.5, Color(0, 0, 0, 0.8))
	draw_circle(at, radius, color)


func _square(at: Vector2, half: float, color: Color) -> void:
	draw_rect(Rect2(at - Vector2.ONE * (half + 1.2), Vector2.ONE * (half + 1.2) * 2.0), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(at - Vector2.ONE * half, Vector2.ONE * half * 2.0), color)


func _diamond(at: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array([at + Vector2(0, -half), at + Vector2(half, 0), at + Vector2(0, half), at + Vector2(-half, 0)])


func _arrow(at: Vector2, angle: float, color: Color, scale_ := 1.0) -> void:
	for grow: float in [1.45, 1.0]:
		var points := PackedVector2Array()
		for corner: Vector2 in [Vector2(6, 0), Vector2(-4, 4.5), Vector2(-2, 0), Vector2(-4, -4.5)]:
			points.append(at + (corner * scale_ * grow).rotated(angle))
		draw_colored_polygon(points, Color(0, 0, 0, 0.8) if grow > 1.0 else color)
