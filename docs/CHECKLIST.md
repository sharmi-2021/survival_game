# Development checklist

A milestone is finished when its tests pass and Jeeva has played it and agreed.

## Milestone 1: playable forest (waiting for play test)

- [x] Godot project, input map, quality presets
- [x] Main menu, settings, loading screen, pause menu
- [x] Forest: terrain, river, waterfall, lake, mountains, trees, grass, rocks, abandoned camp
- [x] Survivor with idle, walk, run, jump, fall and land animations
- [x] Third-person camera with collision and zoom
- [x] Keyboard and mouse, gamepad, touch
- [x] Named Run, Sit, Lie and Jump buttons, slide, automatic sharpness, 30 game steps on phones
- [x] Automated play test
- [x] Browser build, tested in Chrome at desktop and phone size
- [ ] Android build on a real phone
- [x] First play test by Jeeva: browser froze while loading (fixed)

## Milestone 2: play together (waiting for play test)

Jeeva chose the free way: one player hosts and shares a room number. The server version stays the plan for later.

- [x] Create room, share a link or a 5-digit number, join (also during a game), up to 4 players
- [x] Everybody sees everybody move, sit, lie, change weapons, shoot and get hurt; name tags, dots on both maps
- [x] One world: animals, enemies, supplies, chests, buildings, glow walls, day and night, gate, next stage
- [x] A friend can help you up without losing a life
- [x] Test with three games at once (`tests/net_test.tscn`) and with two browsers
- [ ] First room between two real phones on mobile data
- [ ] Later, with accounts: Nakama, PostgreSQL and a match server against cheating

## Milestone 3: survive (waiting for play test)

- [x] Health, hunger, thirst, stamina, temperature, three lives
- [x] Animals: grazing, fleeing, hunting players; footprints
- [x] Hunting, fishing, fruit, water, wood, stone, leaves, healing plants
- [x] Bag with places and weight, crafting, campfire, cooking, shelter, storage box
- [x] Knife, axe, spear, bow, torch, fishing rod
- [x] Pistol, revolver, submachine gun, shotgun, assault rifle, machine gun, hunting rifle, sniper rifle with scope
- [x] Magazines, reloading, spread, recoil, gentle aim help on touch screens
- [x] Helmet, armour vest, large backpack, medical kit
- [x] Shooter layout for phones: two fire buttons, aim, reload, quick eat, drink, heal and cook, pick-up list
- [x] Small map with animals, supplies and chests
- [x] AK-47, M4, MP40, SVD sniper rifle and double-barrel shotgun
- [x] Stage route on both maps: three keys, the gate, the steps to finish and an orange pin to the next place
- [x] Big map: a destination anywhere, a list that finds the nearest animal, gun, gear, water or camp, and a pin that leads there
- [x] Matches: one match and 2 wood light a fire
- [x] Supply drops on a parachute
- [x] Guided first goals with a compass mark
- [x] Automated tests, browser build checked at desktop and phone size
- [ ] Save progress (comes with accounts in Milestone 5)
- [ ] Play test by Jeeva

## Milestone 4: complete Stage 1

- [x] Day and night (8-minute day, set in `sky_cycle.gd`), rain, thunder, fog, snow
- [x] Sit, lie down, flashlight, tent
- [x] Enemies: six kinds, three camps, patrols, night raids
- [x] Three keys, gate, last fight, stage completion, next stage
- [x] Aim point turns red on a target, red hit marks with the damage
- [x] Glow wall: quick cover against shots, bandits and animals
- [x] Stage 2, Frozen Valley: first version with snow
- [ ] Map with discovery, compass markers
- [ ] Daily missions, hidden map, secret cave, three special objects
- [ ] Hidden emergency life, forest flag

## Milestone 5: accounts and payments

- [ ] Accounts, profile, friends, cloud save
- [ ] Payment provider in test mode with verified webhooks
- [ ] Rs 25 extra player slots (players 5 to 8), Rs 90 unlock for Stages 3 to 10
- [ ] Payment history, failures, refunds
- [ ] Google Play billing decision and enrolment

## Milestone 6: Stages 2 to 10

- [ ] One stage at a time, each tested before the next

## Milestone 7: release

- [ ] Performance pass on low-cost phones and browsers
- [ ] Load, cheating and payment security tests
- [ ] Production servers, backups, monitoring
- [ ] Play Store listing, privacy policy, release builds
