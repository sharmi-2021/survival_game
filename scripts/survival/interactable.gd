class_name Interactable
extends RefCounted
## Something the player can use with E or the hand button.

var position := Vector3.ZERO
var reach := 1.9
var seconds := 0.0                 ## Hold time. 0 = a single press.
var prompt: Callable               ## func(survivor) -> String. Empty text hides it.
var use: Callable                  ## func(survivor) -> void
var gesture := "gather"            ## Animation while holding. Empty for none.
var active := true
var item := ""                     ## Item id when taking it is all there is to do.
var state := {}                    ## {"left": amount} for things that can be taken.
var id := ""                       ## The same on every device, for things that can be taken.
var set_left: Callable             ## func(left: int): somebody took from it.
var loot := false                  ## Guns, equipment and supplies: shown from further away.


func _init(at: Vector3, prompt_: Callable, use_: Callable, seconds_ := 0.0, reach_ := 1.9) -> void:
	position = at
	prompt = prompt_
	use = use_
	seconds = seconds_
	reach = reach_
