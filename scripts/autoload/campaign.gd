extends Node
## Which stage is being played, and what the survivor carries into the next one.
## Autoload name: Campaign. Saved when a stage is completed.

const SAVE_PATH := "user://campaign.json"
## One entry per stage. "enemies" multiplies their number, "skill" their aim,
## "eyes" how far they notice you. "fighters" is how many may be after the
## players at the same time. "teams" live in the three camps.
const STAGES: Array[Dictionary] = [
	{"name": "Danger Forest", "about": "Find three keys, survive the night and open the gate", "seed": 2024, "bends": Vector4(14.0, 0.026, 0.6, 7.0),
		"snow": 0.0, "cold": 0.0, "hour": 9.5, "enemies": 1.0, "skill": 0.8, "eyes": 0.75, "fighters": 2, "walkers": 3,
		"teams": [["leader", "scout"], ["leader", "soldier"], ["leader", "scout"]],
		"waves": [[2.0, ["scout"]], [25.0, ["soldier"]], [52.0, ["commander", "scout"]]]},
	{"name": "Frozen Valley", "about": "Stay warm, take the keys and get out of the snow", "seed": 7319, "bends": Vector4(17.0, 0.021, 2.5, 5.0),
		"snow": 1.0, "cold": 1.6, "hour": 13.0, "enemies": 1.2, "skill": 1.2, "eyes": 1.0, "fighters": 3, "walkers": 5,
		"teams": [["leader", "soldier", "scout"], ["leader", "raider", "scout"], ["leader", "sniper", "soldier"]],
		"waves": [[2.0, ["scout", "soldier"]], [25.0, ["raider", "soldier"]], [52.0, ["commander", "soldier", "raider"]]]},
]

var path := SAVE_PATH
var stage := 0                        ## Index into STAGES, the one being played.
var reached := 0                      ## The furthest stage that is open.
var loadout := {}                     ## What the survivor brings along. Empty = start kit.


func _ready() -> void:
	load_from_disk()


func info() -> Dictionary:
	return STAGES[stage]


func title() -> String:
	return "Stage %d: %s" % [stage + 1, info()["name"]]


func has_next() -> bool:
	return stage + 1 < STAGES.size()


## Called when the survivor walks through the gate.
func complete(survivor: Survivor) -> void:
	if has_next():
		reached = maxi(reached, stage + 1)
		loadout = survivor.to_dictionary()
		save_to_disk()


func start(index: int) -> void:
	stage = clampi(index, 0, STAGES.size() - 1)


func save_to_disk() -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Progress could not be saved: %s" % error_string(FileAccess.get_open_error()))
		return
	file.store_string(JSON.stringify({"reached": reached, "loadout": loadout}))


func load_from_disk() -> void:
	if not FileAccess.file_exists(path):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if data is Dictionary:
		reached = clampi(int(data.get("reached", 0)), 0, STAGES.size() - 1)
		loadout = data["loadout"] if data.get("loadout") is Dictionary else {}
