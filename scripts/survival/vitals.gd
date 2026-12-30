class_name Vitals
extends Node
## Health, hunger, thirst, stamina, body temperature and the three lives.
##
## Plain numbers and one tick() function, so in multiplayer the server can run
## the same code and send the values to the players.

signal hurt(amount: float, cause: String)
signal collapsed(cause: String)

const START_LIVES := 3
const MAX_LIVES := 4                  ## Three, plus the one hidden in each stage.
const HUNGER_PER_SECOND := 100.0 / (16.0 * 60.0)
const THIRST_PER_SECOND := 100.0 / (11.0 * 60.0)
const RUN_COST := 9.0                 ## Stamina per second.
const JUMP_COST := 7.0
const STAMINA_REST := 15.0
const NORMAL_TEMPERATURE := 37.0
const COLD := 35.0                    ## Below this the cold does damage.
const SAFE_FALL_SPEED := 13.5

var health := 100.0
var hunger := 100.0
var thirst := 100.0
var stamina := 100.0
var temperature := NORMAL_TEMPERATURE
var lives := START_LIVES
var is_down := false
var is_winded := false                ## Ran out of breath: no running until it recovers.

var _rest_delay := 0.0


## `state` has: running (bool), water_depth (float), warm (bool, near a fire or torch).
func tick(delta: float, state: Dictionary) -> void:
	if is_down:
		return
	var running: bool = state.get("running", false)
	var effort := 1.7 if running else 1.0
	hunger = maxf(0.0, hunger - HUNGER_PER_SECOND * effort * delta)
	thirst = maxf(0.0, thirst - THIRST_PER_SECOND * effort * delta)

	if running:
		spend_stamina(RUN_COST * delta)
	else:
		_rest_delay -= delta
		if _rest_delay <= 0.0:
			var strength := 0.45 if minf(hunger, thirst) < 15.0 else 1.0
			stamina = minf(100.0, stamina + STAMINA_REST * strength * delta)
	if is_winded and stamina > 25.0:
		is_winded = false

	_tick_temperature(delta, state)
	var loss := 0.0
	var cause := ""
	if hunger <= 0.0:
		loss += 0.6
		cause = "hunger"
	if thirst <= 0.0:
		loss += 0.9
		cause = "thirst"
	if temperature < COLD:
		loss += (COLD - temperature) * 0.8
		cause = "cold"
	if loss > 0.0:
		_lose(loss * delta, cause)
	elif minf(hunger, thirst) > 35.0:
		health = minf(100.0, health + 0.55 * delta)


func _tick_temperature(delta: float, state: Dictionary) -> void:
	var depth: float = state.get("water_depth", 0.0)
	var target := NORMAL_TEMPERATURE
	var rate := 0.035
	if state.get("warm", false):
		target = 37.6
		rate = 0.09
	elif float(state.get("air", 37.0)) < 36.9 and depth <= 0.35:
		target = state["air"]
		rate = 0.011
	elif depth > 0.35:
		target = 33.5
		rate = 0.030 * clampf(depth, 0.35, 1.0)
	temperature = move_toward(temperature, target, rate * delta)


func spend_stamina(amount: float) -> void:
	stamina = maxf(0.0, stamina - amount)
	_rest_delay = 0.8
	if stamina <= 0.0:
		is_winded = true


func damage(amount: float, cause: String) -> void:
	if is_down or amount <= 0.0:
		return
	hurt.emit(amount, cause)
	_lose(amount, cause)


func _lose(amount: float, cause: String) -> void:
	health = maxf(0.0, health - amount)
	if health <= 0.0:
		is_down = true
		lives = maxi(0, lives - 1)
		collapsed.emit(cause)


func fall(speed: float) -> void:
	if speed > SAFE_FALL_SPEED:
		damage((speed - SAFE_FALL_SPEED) * 7.0, "a fall")


## Eats, drinks or uses medicine. `item` is an entry of ItemDb.ITEMS.
func consume(item: Dictionary) -> void:
	hunger = clampf(hunger + float(item.get("hunger", 0.0)), 0.0, 100.0)
	thirst = clampf(thirst + float(item.get("thirst", 0.0)), 0.0, 100.0)
	stamina = minf(100.0, stamina + float(item.get("stamina", 0.0)))
	var healing := float(item.get("health", 0.0))
	if healing < 0.0:
		damage(-healing, "bad food")
	else:
		health = minf(100.0, health + healing)


func rest() -> void:
	stamina = 100.0
	health = minf(100.0, health + 40.0)
	hunger = maxf(5.0, hunger - 10.0)
	thirst = maxf(5.0, thirst - 12.0)
	temperature = NORMAL_TEMPERATURE


## Back on your feet after losing a life. Returns false when no life is left.
func stand_up() -> bool:
	if lives <= 0:
		return false
	is_down = false
	is_winded = false
	health = 60.0
	hunger = maxf(hunger, 45.0)
	thirst = maxf(thirst, 45.0)
	stamina = 100.0
	temperature = NORMAL_TEMPERATURE
	return true


func add_life() -> bool:
	if lives >= MAX_LIVES:
		return false
	lives += 1
	return true


func to_dictionary() -> Dictionary:
	return {"health": health, "hunger": hunger, "thirst": thirst, "stamina": stamina, "temperature": temperature, "lives": lives}
