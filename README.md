# 100 Days: The Last Survivors

An online 3D survival adventure for Android and desktop browsers, built with Godot 4 and GDScript.

**Play in the browser:** https://sharmi-2021.github.io/survival_game/

**Current state: Milestones 1 to 3 of 7, and part of 4.** There are two stages to play alone or with up to three friends: Danger Forest and Frozen Valley, with day and night, weather, armed enemies and a gate at the end. Milestone 3 was built before multiplayer (Milestone 2) at the owner's choice. Accounts and payments are not built yet; the main menu shows those entries disabled, with the milestone that brings them.

## Run it

1. Download **Godot 4.7.2, standard version** (not .NET) from <https://godotengine.org/download/archive/4.7.2-stable/>. It is one file and needs no installer.
2. Clone this repository: `git clone https://github.com/sharmi-2021/survival_game.git`
3. Open Godot, choose **Import**, pick `project.godot`, and wait for the first import to finish.
4. Press **F5**.

No plugins, add-ons or accounts are needed. [docs/SETUP.md](docs/SETUP.md) covers browser and Android builds.

## Controls

| Action | Keyboard and mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD or arrow keys | Left stick | Left thumb, stick appears where you touch |
| Look | Mouse (click to capture) | Right stick | Drag on the right side |
| Run | Hold Shift | B, or press left stick | Run button (one tap runs straight ahead), or push the stick far out |
| Slide | V while running | | Sit while running |
| Jump | Space | A | Jump button |
| Sit (crouch) | V | | Sitting person button |
| Lie down | Z | | Lying person button |
| Flashlight | T | | Light button at the top, shown when it is dark |
| Take, open, drink, cook | E (hold for some things) | | Tap the action button |
| Shoot, or use the item in hand | Left mouse button or F | | Fire button (right or left thumb); drag it to turn |
| Aim, scope | Hold right mouse button | | Tap the aim button on and off |
| Reload | R | | Reload button |
| Big map | M | | Tap the small map |
| Eat, drink, heal | G, H, X | | Eat, Drink and Heal buttons |
| Make a fire and cook | C | | Cook button |
| Glow wall for cover | N or middle mouse button | | Button with three plates |
| Pick up things nearby | E | | Tap them in the list on the right |
| Bag and crafting | Tab, I or B | | Bag button |
| Belt | 1 to 6, Q for the next item | | Tap a belt slot |
| Zoom | Mouse wheel | | Pinch on the right side |
| Pause | Esc | Start | Pause button |

Touch controls appear by themselves on phones. To try them on a PC with a touch screen, set **Settings > Touch controls > Always on**.

## Play with friends

1. One player taps **Play with friends > Create room** and then **Share the link**. The number of the room is shown too.
2. The others tap the link, or choose **Join room** and type the number. They can also come in after the start.
3. The host taps **Start**.

Up to 4 can play. It is free and needs no account. The world runs on the host's device, so the host keeps the game open and in front. When the host leaves, the game ends for everybody. If a friend goes down, stand next to them and use the action button to help them up; they keep that life. More players bring more enemies. Everybody's own bag runs on their own device, so play with people you trust.

## First day

Round pictures mark guns and supplies, white dots mark plants, wood and stones. The orange mark leads to the current goal.

- **Food:** pick berries and apples, catch fish at the water with a fishing rod, or hunt. Cook meat and fish at a campfire, because raw meat can make you ill.
- **Water:** drink at the river, or fill a flask. River water is only safe after boiling it at a campfire.
- **First tools:** open the two crates at the camp. Stone, wood and leaves from the ground make rope, an axe, a spear, a bow and arrows.
- **Guns:** you start with a pistol. An AK-47 lies about 11 m from the start and an SVD sniper about 32 m away. There are thirteen guns: pistol, revolver, submachine gun, MP40, AK-47, M4, assault rifle, machine gun, hunting rifle, SVD, sniper rifle, pump shotgun and double-barrel shotgun. Ammo is picked up by walking over it.
- **Equipment:** a helmet and an armour vest soften bites, a large backpack carries more, and a medical kit heals you completely.
- **The way to the end:** the big map opens with the whole forest: three camps with a key each, the gate at the end and an orange line from one to the next. The four steps are listed beside it. An orange pin in the forest points to the next key, then to the gate.
- **Big map:** open it with M or by tapping the small map. Tap anywhere to set a destination, or choose an animal, gun, helmet, matches, water or camp in the list to go to the nearest one. A blue pin and the distance lead you there. Drag to move the map, and zoom with the wheel, two fingers or the buttons. The game goes on while the map is open.
- **Meat:** stand by the dead animal with a knife in the bag and hold E, or tap Cook to cut and cook in one go.
- **Aim point:** it turns red when a shot would hit an enemy or animal, with a ring around it for a headshot. A red point and a number show where you hit and how much damage it did.
- **Glow wall:** press the wall button and cover jumps up in front of you. It stops bullets, bandits and wolves for two minutes or until it is shot to pieces. You start with 3, find more in loot and supply drops, and can craft one from 3 stones and 2 leaves.
- **Fire:** one match and 2 wood make a campfire. Without matches you need 4 wood and 4 stones. The Cook button does it all.
- **Supply drops:** crates with strong guns come down on a parachute, the first one after about a minute. The map shows where they land.
- **Small map:** round dots are animals, yellow squares are guns and supplies, brown squares are chests.
- **Lives:** you have three hearts. You lose one when your health reaches zero.

## Finishing a stage

- **Enemies:** three camps (red, numbered circles on the big map) with two people each, and a few who walk through the forest alone. They look for food, sit at the fire or sleep in a tent, and shoot only after they see you or when you shoot them. Never more than two are after you at once in the first stage, three in the second. They see less of you when you sit or lie down, in fog and at night, and after a shot the nearest one comes to look. A red arc shows where you were hit from.
- **Keys:** the leader of each camp drops a gate key. Three keys open the gate in the north.
- **Gate:** the motor needs 80 seconds and only runs while you are within 30 m. The noise brings enemies one by one, the last with a commander who must be beaten. Then walk through.
- **Night:** falls after about four minutes and lasts about three. It is cold, and sometimes one or two bandits walk past without knowing where you are. Stay near a fire or hold a torch to keep warm. The flashlight helps you see and also makes you easier to see.
- **Tent:** one lies in the forest, or make one from 4 wood, 12 leaves and 3 rope. At night you can sleep in it until morning if nobody is fighting you. You also wake up there after losing a life.
- **Next stage:** Frozen Valley is colder and has more enemies. You keep your bag. The open stage and your bag are saved in the browser when you finish a stage; the middle of a stage is not saved.

## Documents

- [Architecture](docs/ARCHITECTURE.md): how the whole game will fit together, folder by folder
- [Setup](docs/SETUP.md): editor, browser build, Android build, tests, rebuilding assets
- [Development checklist](docs/CHECKLIST.md): what is done and what comes next
- [Asset licences](docs/ASSETS.md)
