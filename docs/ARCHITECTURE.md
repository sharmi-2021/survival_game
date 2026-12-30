# Technical architecture

Milestones 1 and 3 exist. The rest is the plan, with the milestone that builds it.

## The whole system

```
 Android app / browser (Godot 4.7 client)
        |  HTTPS + secure WebSocket (WSS)
        v
 Nakama ------------------------ PostgreSQL
   accounts, profiles, friends,     players, rooms, progress,
   rooms, invite codes, chat,       purchases, payment history
   progress, purchase checks
        |  starts a match, passes signed join tickets
        v
 Godot dedicated servers (headless, one process per room)
   run the real game rules: movement, animals, health, items, missions
        ^
        |  payment webhooks (signed)
 Payment provider --> purchase endpoint in Nakama --> PostgreSQL
```

### Why this split

| Decision | Reason |
|---|---|
| Nakama for everything around the match | It already provides accounts, friends, chat, storage and matchmaking, and it stores its data in PostgreSQL. |
| Headless Godot as the match server | The server must know the terrain, trees and physics to reject cheating. Running the same Godot project means movement code exists once. |
| WebSocket transport | Browsers cannot open the raw UDP connections that Godot's default ENet transport uses. One transport for both platforms also lets Android and browser players share a room. |
| Compatibility renderer (OpenGL ES 3 / WebGL 2) | The only Godot renderer that runs in browsers. It is also the safest one for low-cost Android phones. |
| Web build without threads | It runs on any normal web host. Threaded builds need special cross-origin headers. |

### Rules that keep it secure

1. The client sends **inputs**, never results. The server decides positions, damage, items and progress.
2. The client never tells the server that a payment succeeded. The provider's signed webhook does, and the backend confirms it with the provider before it unlocks anything.
3. Secret keys live only in server environment variables, never in this repository or in the exported game.
4. A paid fifth to eighth player gets a join ticket only after the server has seen the verified payment.

### How playing together works now

Jeeva chose rooms without a server: one player's device is the host.

- `scripts/net/room_link.gd` finds the devices. The public PeerJS broker (`0.peerjs.com`) passes on the first messages under the name `hundred-days-survivors-<number>`. After that WebRTC connects the devices directly, or through PeerJS' free relay when a network does not allow that. Both are free public services without a promise to stay available. `BROKER` and `ICE` are the only lines to change for our own.
- `scripts/autoload/net.gd` (`Net`) knows the room, the players and the stage.
- `scripts/net/world_sync.gd` keeps the stage equal. The host runs animals, enemies, time, supply drops and the gate, and sends snapshots 10 times a second. Every player sends their own body 15 times a second. Taken items, chests, buildings and walls are events that always pass through the host, who keeps the latest one per thing for players who come later.
- Every stage is built from the same seed on each device, so only changes travel.
- This is **not safe against cheating**: everybody's health and bag run on their own device. Paid slots and rankings need the server version above first.
- An Android app will need the `webrtc-native` extension. Browsers have WebRTC built in.

### Multiplayer readiness already in M1

- `PlayerInput` holds only a move vector, a run flag and a jump flag. `PlayerController` reads nothing else. In M2 the server fills the same fields from network packets.
- Terrain, trees and rocks come from one seed, so a room only has to share a number instead of a map. Graphics quality never changes where a tree stands.
- `Vitals`, `Inventory`, `Recipes` and `Combat` hold the rules without any drawing, so the match server can run them. **Until M2 they run on the player's own device, so they are not cheat-proof yet.**
- A new gun needs only an entry in `ItemDb` (damage, magazine, rate, spread, sound) and a mesh with the same name in `tools/build_items.py`.
- Movement runs in fixed physics ticks (60 per second), and drawing is interpolated separately.

## Payments: decide before M5

The game sells digital goods, so two sets of rules apply:

- **Browser:** an Indian provider such as Razorpay or Cashfree works directly (UPI, cards, wallets).
- **Google Play:** Play's own billing is the default. [Google's programme for India](https://support.google.com/googleplay/android-developer/answer/13306652) lets a game also offer another provider, but you must enrol, meet its conditions, report every sale, and still pay a service fee that is 4 percentage points lower.

A purchase is stored against the player's account, not the device, so a stage bought in the browser also opens on Android.

## Folder structure

```
project.godot               engine settings, input map, autoloads
export_presets.cfg          browser and Android export settings
default_bus_layout.tres     audio buses: Music, Effects, Ambience
assets/
  audio/                    generated sounds (WAV)
  fonts/                    Oswald, Barlow (open licence)
  icons/                    pictures of the items
  models/                   survivor, forest kit, items, four animals
  shaders/                  terrain, foliage, bark, rock, water, waterfall, sky
  textures/                 generated textures and leaf cards
scenes/
  ui/main_menu.tscn         first scene
  player/player.tscn        character, collision, camera
  world/forest_stage.tscn   Stage 1
scripts/
  autoload/                 always loaded
    game_settings.gd          options and quality presets
    picture_keeper.gd         automatic sharpness: fewer lines when slow, more when fast
    scene_loader.gd           loading screen and scene changes
    sound_bank.gd             short sounds
  core/layers.gd            physics layer names
  player/
    player_input.gd           keyboard, gamepad, touch -> intents
    player_controller.gd      movement rules
    player_visual.gd          animation and footsteps
    camera_rig.gd             third-person camera
    survivor.gd               bag, item in hand, eating, crafting, building
    combat.gd                 melee, bow, guns, reloading, fishing
    interactor.gd             finds what the E button acts on
  items/
    item_db.gd                every item and its numbers
    inventory.gd              places, stacks and weight
    recipes.gd                what can be made from what
  survival/
    vitals.gd                 health, hunger, thirst, warmth, lives
    survival_world.gd         things to gather, chests, everything placed
    interactable.gd, campfire.gd, supply_chest.gd, supply_drop.gd, built_shelter.gd
    goals.gd                  guided first day
  animals/
    animal.gd                 one animal: senses, fleeing, attacking
    wildlife.gd               herds, respawning, footprints
  world/
    forest_stage.gd           builds the stage step by step
    forest_terrain.gd         height, river, mountains, collision
    river_water.gd            water surface, waterfall, spray
    vegetation.gd             trees, plants, rocks, logs
    grass_field.gd            grass around the camera
    forest_ambience.gd        wind, river, birds
    forest_kit.gd             reads models by name
    materials.gd              shared materials
  ui/
    main_menu.gd, game_hud.gd, settings_panel.gd,
    touch_controls.gd, compass.gd, ui_kit.gd,
    survival_hud.gd, minimap.gd, map_panel.gd, waypoint.gd, pickup_row.gd, bag_panel.gd, item_button.gd
tests/                      automated play test
tools/                      scripts that generate the assets
docs/                       this folder
```

Later milestones add `scripts/net/` (M2), `scripts/missions/` (M4), `server/` for Nakama modules, SQL migrations and Docker files (M2 and M5), and one scene per stage in `scenes/world/` (M6).

## Stages, night and enemies

- `scripts/autoload/campaign.gd` lists the stages (land seed, river shape, snow, cold, number and skill of enemies) and keeps what the player carries to the next one. A new stage is a new entry there.
- `scripts/world/sky_cycle.gd` is the only place that changes time, weather, sun, fog and sky. The sky picture is baked again only every 2.5 seconds.
- Fire, torch and flashlight are worked out in `assets/shaders/night.gdshaderinc` from a few global values, not with Godot lights, because each real light would add programs to compile and freeze the browser.
- `scripts/enemies/enemy.gd` is one enemy, `enemy_force.gd` places them, decides how many may be after the players at once (`fighters` in `campaign.gd`) and works out their shots. `scripts/core/body_shape.gd` says where a shot hits a person; players and enemies share it.
- `scripts/survival/gate.gd` runs the last fight.
- Bodies far from every player move in steps of 2 or 4 (`Wildlife.pace_at`). `tools/measure_logic.tscn` prints what a game step costs.

## Mobile and browser performance

- Trees, plants and rocks are drawn as MultiMeshes in 36 map regions. Trees swap to light versions with distance.
- Grass exists only around the camera and is created as you walk.
- Low, Medium and High change resolution scale, shadows, grass and draw distance. Phones start on Low, browsers on Medium, desktop on High.

## Loading without freezing the page

A browser shows "This page isn't responding" when one frame takes too long. Three rules prevent that:

- `scripts/world/graphics_warmup.gd` draws one object per material, one per frame, behind the loading screen. **A new shader must be added to its list.**
- Long loops call `await Pace.breathe()` (`scripts/core/pace.gd`), which lets a frame pass every 24 ms.
- The shared browser build uses the engine patch in `tools/engine/`.
