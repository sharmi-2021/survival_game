class_name Materials
## Creates each world material once and shares it. Shaders are in assets/shaders.

const TEXTURES := "res://assets/textures/"
const SHADERS := "res://assets/shaders/"

static var _cache: Dictionary[String, Material] = {}


## Finds the material for a surface of forest_kit.glb by its material name.
static func for_surface(surface_name: String, far := false) -> Material:
	match surface_name:
		"Bark":
			return _shader("bark", "bark", {"tex": "bark", "tex_n": "bark_n"})
		"Wood":
			return _shader("wood", "bark", {"tex": "bark", "tex_n": "bark_n"}, {"tint": Color(1.5, 1.2, 0.85)})
		"Char":
			return _shader("char", "bark", {"tex": "bark", "tex_n": "bark_n"}, {"tint": Color(0.22, 0.2, 0.2)})
		"LeafPine":
			return _shader("pine", "foliage", {"tex": "leaf_pine"}, {"tint": Color(0.98, 1.0, 0.86), "flutter": 0.0 if far else 0.02})
		"LeafBroad":
			return _shader("broad", "foliage", {"tex": "leaf_broad"}, {"tint": Color(1.0, 0.96, 0.8)})
		"LeafFern":
			return _shader("fern", "foliage", {"tex": "leaf_fern"}, {"wind_strength": 0.05})
		"LeafGrass":
			return _shader("grass", "foliage", {"tex": "leaf_grass"}, {"wind_strength": 0.09, "flutter": 0.02})
		"Rock":
			return _shader("rock", "rock", {"tex": "rock", "tex_moss": "ground_grass"})
	push_warning("No material for surface '%s'" % surface_name)
	return null


## Skin, clothes and gear of survivor.glb.
static func survivor(surface_name: String, outfit := Color.WHITE) -> Material:
	var look := {"roughness": 0.9, "brightness": 1.9}
	match surface_name:
		"Skin":
			look = {"roughness": 0.62, "brightness": 1.0}
		"Eye":
			look = {"roughness": 0.12, "brightness": 1.0}
		"Item":
			look = {"roughness": 0.75, "brightness": 1.5}
		"Fur":
			look = {"roughness": 0.92, "brightness": 2.0}
		"Glow":
			look = {"roughness": 0.35, "brightness": 1.0, "glow": 0.8}
		"Leather":
			look["roughness"] = 0.6
	var key := "survivor_" + surface_name
	if outfit != Color.WHITE and not surface_name in ["Skin", "Eye"]:
		key += outfit.to_html()
		look["tint"] = Vector3(outfit.r, outfit.g, outfit.b)
	return _shader(key, "survivor", {}, look)


static func terrain() -> Material:
	return _shader("terrain", "terrain", {
		"tex_floor": "ground_forest", "tex_floor_n": "ground_forest_n", "tex_grass": "ground_grass",
		"tex_rock": "rock", "tex_rock_n": "rock_n", "tex_noise": "noise"})


static func water() -> Material:
	return _shader("water", "water", {"tex_n": "water_n", "tex_noise": "noise"})


static func waterfall() -> Material:
	return _shader("waterfall", "waterfall", {"tex_noise": "noise"})


static func sky() -> Material:
	return _shader("sky", "sky", {"tex_noise": "noise"})


## Sets the distance at which grass and small plants shrink away.
static func set_plant_fade(grass_radius: float, plant_distance: float) -> void:
	_fade(for_surface("LeafGrass"), grass_radius)
	_fade(for_surface("LeafFern"), plant_distance)


static func _fade(material: ShaderMaterial, distance: float) -> void:
	material.set_shader_parameter("fade_start", distance * 0.7)
	material.set_shader_parameter("fade_end", distance)


static func soft_particle() -> Material:
	if not _cache.has("particle"):
		var gradient := Gradient.new()
		gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
		var texture := GradientTexture2D.new()
		texture.gradient = gradient
		texture.fill = GradientTexture2D.FILL_RADIAL
		texture.fill_from = Vector2(0.5, 0.5)
		texture.fill_to = Vector2(0.5, 0.0)
		texture.width = 64
		texture.height = 64
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		material.vertex_color_use_as_albedo = true
		material.albedo_texture = texture
		_cache["particle"] = material
	return _cache["particle"]


static func _shader(key: String, shader: String, textures: Dictionary, values := {}) -> ShaderMaterial:
	if not _cache.has(key):
		var material := ShaderMaterial.new()
		material.shader = load(SHADERS + shader + ".gdshader")
		for uniform_name: String in textures:
			material.set_shader_parameter(uniform_name, load(TEXTURES + textures[uniform_name] + ".png"))
		for uniform_name: String in values:
			material.set_shader_parameter(uniform_name, values[uniform_name])
		_cache[key] = material
	return _cache[key]
