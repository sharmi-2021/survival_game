# Setup

## What you need

| For | Install |
|---|---|
| Playing and editing | [Godot 4.7.2 standard](https://godotengine.org/download/archive/4.7.2-stable/), Git |
| Browser build | Godot's export templates (inside the editor) |
| Android build | Export templates, JDK 17, Android SDK (easiest through [Android Studio](https://developer.android.com/studio)) |
| Changing generated assets (optional) | Python 3 with `pip install bpy numpy pillow scipy` |

One plugin is included: `addons/webrtc_native`, which lets the app and the desktop editor join rooms.

## Open and play

1. Start Godot, choose **Import**, select `project.godot`.
2. The first import compresses all textures and can take a few minutes. Later starts are quick.
3. **F5** plays from the menu. To jump straight into the forest, open `scenes/world/forest_stage.tscn` and press **F6**.

## Browser build

1. **Editor > Manage Export Templates > Download and Install** (once).
2. **Project > Export > Web > Export Project**, to `build/web/index.html`.
3. Browsers refuse to run it from a file path, so serve the folder:
   `python -m http.server 8000 --directory build/web`, then open <http://localhost:8000>.

Command line: `godot --headless --path . --export-release "Web" build/web/index.html` (create `build/web` first).

To put it online, upload the contents of `build/web` to any static host with HTTPS. No special headers are needed.

## Public page

The game is on GitHub Pages: https://sharmi-2021.github.io/survival_game/. After a new browser build, run `tools/deploy_pages.sh`. It replaces the `gh-pages` branch, and GitHub updates the page about a minute later.

## Download page

Vercel serves the `site` folder of `main`: a page with the Android app. For a new version, copy `build/android/100days.apk` to `site/` and change the version on `site/index.html`.

## Android build

1. Install JDK 17 and Android Studio. In Android Studio's SDK Manager install platform 36, build-tools 36.1.0 and platform-tools.
2. In Godot, open **Editor Settings > Export > Android** and set **Java SDK Path** and **Android SDK Path**.
3. On the phone, turn on Developer options and **USB debugging**, then connect it.
4. Press the phone icon at the top right of the editor to install and run.
   For a file you can share: `GODOT=<path to godot> tools/build_android.sh <folder with the signing key>`.

The signing key is kept outside this public repository. Every update must be signed with the same key and have a higher `version/code` in `export_presets.cfg`.
The app needs a 64-bit phone with Android 7 or newer. App and browser players can share a room when both have the same `config/version`.

The package name is `com.hundreddays.lastsurvivors`. Change it before the first Play Store upload if you want another one; it is fixed after that. Never commit your release keystore.

## Tests

```
godot --headless --path . res://tests/test_runner.tscn
```

This plays the real stage without a window: movement, camera, touch, pause, gathering, crafting, building, drinking, hunting, every weapon, animals, the bag and losing a life. Exit code 0 means everything passed.

Add `--fixed-fps 60` before `--path` to run faster than real time, and test names after `--` to run only those, for example `-- bow rifle`.

`res://tools/capture_survival.tscn` takes pictures of items, animals and screens.

## Rebuilding assets

All models, textures and sounds are made by scripts, so they can be changed and rebuilt:

```
python3 tools/build_textures.py  assets/textures
python3 tools/build_audio.py     assets/audio
python3 tools/build_nature.py    assets/models/forest_kit.glb
python3 tools/build_animals.py   assets/models
python3 tools/build_items.py     assets/models/items.glb assets/icons
python3 tools/build_character.py <makehuman>/makehuman/data assets/models/survivor.glb
```

The last one needs a copy of <https://github.com/makehumancommunity/makehuman> for the CC0 body mesh.

**Using your own models:** export a `forest_kit.glb` from Blender that keeps the object names (`pine_a`, `pine_a_lod1`, `rock_a`, ...) and material names (`Bark`, `LeafPine`, `Rock`, ...). For a new character, keep the animation names `idle`, `walk`, `run`, `jump`, `fall`, `land` and the bones `Toes.L` and `Toes.R`.

## Common problems

| You see | Do this |
|---|---|
| "Failed to load script" right after cloning | Let the first import finish, then reopen the project. |
| Browser build stays black | It was opened as a file. Serve it over HTTP as shown above. |
| Slow on a phone or old laptop | **Settings > Graphics quality > Low**, and **Sharpness > Smooth**. Automatic sharpness adjusts itself while you play. |
| Mouse does not turn the camera | Click once in the game window. |

## Testing rooms

`godot --headless --path . res://tests/net_test.tscn` starts three games on this computer that play together (about a minute).

In browsers without internet: `npx peerjs --host 127.0.0.1 --port 9000 --path /`, then open the game with `?broker=9000`.
A link with `?room=12345` joins that room.
