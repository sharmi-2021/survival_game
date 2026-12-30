# 100 Days: The Last Survivors

An online 3D survival adventure for Android and desktop browsers, built with Godot 4 and GDScript.

**Current state: Milestones 1 and 3 of 7.** You can explore the first forest alone, gather, hunt, cook, craft, build a camp and fight with a spear, axe, bow or rifle. Milestone 3 was built before multiplayer (Milestone 2) at the owner's choice. Multiplayer, missions, saved progress and payments are not built yet; the main menu shows those entries disabled, with the milestone that brings them.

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
| Run | Hold Shift | B, or press left stick | Run button, or push the stick far out |
| Jump | Space | A | Jump button |
| Take, open, drink, cook | E (hold for some things) | | Tap the action button |
| Shoot, or use the item in hand | Left mouse button or F | | Fire button (right or left thumb); drag it to turn |
| Aim, scope | Hold right mouse button | | Tap the aim button on and off |
| Reload | R | | Reload button |
| Eat, drink, heal | G, H, X | | Eat, Drink and Heal buttons |
| Make a fire and cook | C | | Cook button |
| Pick up things nearby | E | | Tap them in the list on the right |
| Bag and crafting | Tab, I or B | | Bag button |
| Belt | 1 to 6, Q for the next item | | Tap a belt slot |
| Zoom | Mouse wheel | | Pinch on the right side |
| Pause | Esc | Start | Pause button |

Touch controls appear by themselves on phones. To try them on a PC with a touch screen, set **Settings > Touch controls > Always on**.

## First day

Round pictures mark guns and supplies, white dots mark plants, wood and stones. The orange mark leads to the current goal.

- **Food:** pick berries and apples, catch fish at the water with a fishing rod, or hunt. Cook meat and fish at a campfire, because raw meat can make you ill.
- **Water:** drink at the river, or fill a flask. River water is only safe after boiling it at a campfire.
- **First tools:** open the two crates at the camp. Stone, wood and leaves from the ground make rope, an axe, a spear, a bow and arrows.
- **Guns:** you start with a pistol. A shotgun is in a crate at the camp, and submachine guns, assault rifles, revolvers, hunting rifles, machine guns and sniper rifles lie in the forest. Ammo is picked up by walking over it.
- **Equipment:** a helmet and an armour vest soften bites, a large backpack carries more, and a medical kit heals you completely.
- **Small map:** round dots are animals, yellow squares are guns and supplies, brown squares are chests.
- **Lives:** you have three hearts. You lose one when your health reaches zero.

Progress is not saved yet, so reloading the page starts a new day.

## Documents

- [Architecture](docs/ARCHITECTURE.md): how the whole game will fit together, folder by folder
- [Setup](docs/SETUP.md): editor, browser build, Android build, tests, rebuilding assets
- [Development checklist](docs/CHECKLIST.md): what is done and what comes next
- [Asset licences](docs/ASSETS.md)
