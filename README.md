# 100 Days: The Last Survivors

An online 3D survival adventure for Android and desktop browsers, built with Godot 4 and GDScript.

**Current state: Milestone 1 of 7.** You can walk, run and jump through the first forest with keyboard and mouse, a gamepad, or touch. Multiplayer, survival needs, missions and payments are not built yet; the main menu shows those entries disabled, with the milestone that brings them.

## Run it

1. Download **Godot 4.7.2, standard version** (not .NET) from <https://godotengine.org/download/archive/4.7.2-stable/>. It is one file and needs no installer.
2. Clone this repository: `git clone https://github.com/sharmi-2021/survival_game.git`
3. Open Godot, choose **Import**, pick `project.godot`, and wait for the first import to finish.
4. Press **F5**.

No plugins, add-ons or accounts are needed for Milestone 1. [docs/SETUP.md](docs/SETUP.md) covers browser and Android builds.

## Controls

| Action | Keyboard and mouse | Gamepad | Touch |
|---|---|---|---|
| Move | WASD or arrow keys | Left stick | Left thumb, stick appears where you touch |
| Look | Mouse (click to capture) | Right stick | Drag on the right side |
| Run | Hold Shift | B, or press left stick | Run button, or push the stick far out |
| Jump | Space | A | Jump button |
| Zoom | Mouse wheel | | Pinch on the right side |
| Pause | Esc | Start | Pause button |

Touch controls appear by themselves on phones. To try them on a PC with a touch screen, set **Settings > Touch controls > Always on**.

## Documents

- [Architecture](docs/ARCHITECTURE.md): how the whole game will fit together, folder by folder
- [Setup](docs/SETUP.md): editor, browser build, Android build, tests, rebuilding assets
- [Development checklist](docs/CHECKLIST.md): what is done and what comes next
- [Asset licences](docs/ASSETS.md)
