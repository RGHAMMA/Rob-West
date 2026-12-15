# Handoff for new threads

Read this first. It's the short version of everything a fresh Claude thread
needs to pick up Rob West without rereading old threads. The full player-facing
feature list and setup steps are in the [README](../README.md).

Last updated after the edges, fly, creek and Braves batch (December 2026).

## The game in one minute

Rob West is a western faction game for Roblox (server size 45). Players pick a
faction, gather their own resource, and trade or fight for the other two to
build up a base. Mostly placeholder blocks; the first store models are in
(scenery, animals, horse, teepees, guns; see Store models below).

| Faction | Home area | Resource | How they get it | Ranged weapon |
| --- | --- | --- | --- | --- |
| **Braves** (id `Warriors` in code and saves) | Braves' Lands, north-west forest | Meat and Hide | Hunting deer and buffalo, game traps on game trails | Bow |
| **Settlers** | Settler Valley, prairie south of the river | Gold | Gold rocks, river gold, mines at the diggings | Single Action (id `SixShooter`) |
| **Outlaws** | Outlaw Badlands, south-east by the desert | Gunpowder | Powder kegs, powder depots, raiding wagons, toll booths | Single Action (id `SixShooter`) |

The neutral **Trading Post** in the middle is a no-fighting town: a western
main street (east to west) with enterable buildings (layout in `Shared/Town`,
built by `TownBuilder`). No-man's-land
holds bandit camps, the ghost town, the Nitro Express train, supply wagons (gunpowder and metal, two trails),
wild horses, weekly events (Gold Rush, Stampede, Dust Storm) and the bounty
board. Wanted level brings lawmen.

## Standing rules

1. **Every new or changed feature goes into the admin console.** Items,
   weapons, NPCs, animals, locations, events: the place owner must be able to spawn it,
   test it and travel to it. That means a command in `AdminService.luau`
   (`add("name", "usage", "help", fn)`), a button on the right tab in
   `AdminConsole.luau` (Spawn, Travel, Me, World), a named place in
   `buildPlaces()` if it's somewhere on the map, and a line in the README's
   admin section.
2. **All tunable numbers live in `src/shared/Config.luau`.** Map shapes live in
   `src/shared/Landscape.luau` (Classic) and `src/shared/CoastalShapes.luau`
   (Coastal). There are **two maps**: check that a map change goes into the
   right one, and that new features work on both (see Two maps below).
3. **The server checks everything.** Clients only ask; services validate.
4. **Keep the README current.** Update the feature table and the admin command
   list in the same PR as the feature.
5. **Bump `Config.Map.LayoutVersion`** whenever the map layout changes, so old
   saved maps get rebuilt. Each map has its own: Classic's is in `Config.Map`,
   Coastal's in the `if COASTAL then` block at the end of Config. Bump `Config.Map.SceneryVersion` when only the
   scenery, town or faction decorations change: kept maps then swap just those.
6. Write to the place owner in plain, non-technical language. The place owner tests in Studio, not code.

## How the place owner works

- **Get code:** GitHub Desktop, **Fetch origin** then **Pull** on the working
  branch `claude/project-thread-5wa89d` (also the repo's default branch).
- **Sync to Studio:** VS Code Rojo extension, start `default.project.json`,
  then **Plugins > Rojo > Connect** in Studio.
- **After any map change:** in Studio edit mode, open the Command Bar and run
  ```
  require(game.ServerScriptService.Server.MapBuilder).Rebuild()
  ```
  then press **Ctrl+S**. If it builds an old map, reopen the place first.
- **Test:** press Play, open the admin console with **`** and use commands
  such as `help`, `tp <place>`, `tpmap <x> <z>`, `railcheck`, `trainladder`,
  `train`, `wagon`, `kegs 2`, `give all 500`, `weapon all`, `clear`.
- **Merging:** each thread works on its own `claude/...` branch and opens a PR
  **into `claude/project-thread-5wa89d`** (not main). The place owner merges, or asks
  Claude to. Before opening a PR, merge the latest working branch in to avoid
  conflicts, since several threads land there.

## Code map

```
src/shared/   Config (all numbers), Landscape (biomes, hills, river, lake,
              railway), Zones, Rules, WeaponLooks, WeaponSounds
src/server/   Main.server starts every service
src/client/   Main.client starts the UI
```

| Area | Files |
| --- | --- |
| Map | `MapBuilder` (builds terrain and parts, `Rebuild()` for edit mode), `Landscape`, `Zones` |
| Town | `Town` (shared: street, building list, named spots like `GeneralStoreCounter`, `StableCounter`, `StableHitchRail`, `BountyBoard`, and each building's trader spot), `TownBuilder` (walls with door and window openings, furniture). Services put their prompts at the named spots, so moving a building moves its counter too |
| Admin | `AdminService` (server commands, places list), `AdminConsole` (client GUI, tabs) |
| Resources | `ResourceService` (gold rocks, river gold, kegs, deer, buffalo, game trail spots), `LumberService` (chopping trees, fallen trees), `GearService` (pickaxe), `Inventory` |
| Properties | `PropertyService` (toll booths, game traps, mines: one shared system for sites, tiers, production, upkeep, repairs, trap resets, dynamite, claim jumping, offline catch-up, saving; numbers in `Config.Properties`), `PropertyModels` (looks and worker NPCs), `DirtProcessorService` (tier 2 base add-on, pay dirt into gold), `LongAction` (timed stand-still actions) |
| Long actions | server `Progress` sets the bar; client `ProgressBar` draws it (also for hold prompts over 2 s); `GatherAnimation` poses (PickUp, Mine, Chop, Haul, Process) |
| Combat | `CombatService`, `WeaponService`, `NpcGun`; client `WeaponController`, `AimController`, `CombatAnimation`, `Effects`. Blender guns: `GunModels` (generated measurements), `WeaponLooks.FitGun`, `assets/guns` |
| NPCs | `BotService`, `NpcOutfits`, `BanditService`, `GhostTownService`, `LawService`, `WagonService`, `TrainService` |
| Animals and horses | `AnimalModels`, `ResourceService` (herds, spawn regions, flee and buffalo charge AI), `HorseService`; client `HorseControls`, `HorseAnimation` |
| Bases and trade | `BaseService` (bases, land claims), `TradeService`, `LootService`, `ItemService` |
| Systems | `SaveService`, `EventService`, `BountyService`, `CosmeticService`, `NitroService` |
| UI | `Ui`, `Hud`, `InventoryMenu` (B), `MapScreen` (M), `FactionPicker`, `TradeUi`, `WeaponsMenu`, `BountyBoard`, `PromptUi`, `CameraLock` |
| Movement | `Movement` (server): the **only** code that sets a player's WalkSpeed and jump. Use `Movement.Root(player, key, onMoveInput)` to hold someone in place and `Movement.SetCap(player, key, speed)` to slow them; never write `Humanoid.WalkSpeed`/`JumpPower`/`JumpHeight` on a player directly. Riding height goes through `Movement.SetHeightBoost` (an offset, not a saved value). Client `RootedInput` reports move/jump presses while rooted. Admin: `movement`, `unroot` |
| Busy actions | `LongAction.Begin(player, {Action, Period, FaceTowards, Text, Seconds})` returns a `finish` function; it is the only code that sets `GatherAction` attributes and the progress bar. `LongAction.Run` for timed rounds. Never set those attributes or call `Progress` directly |
| Store models | `Shared/Assets` finds the place owner's Creator Store models in **ReplicatedStorage > Assets** (place file only, not Rojo; backup in `assets/RobWestAssets.rbxm`), copies, turns, scales and welds them. `Config.Assets.Models` (turn/size/sink per model, animal `Rig` joint maps), `Config.Assets.WeaponSkins`, `Config.Assets.Scenery` (per-biome mix, forest, wheat field), `Config.Assets.ShowSights`. Every user falls back to the old blocks if a model is missing. `MapBuilder.Build` calls `Assets.EnsureCollected()` first, which moves models from the top of Workspace into the folder (scripts stripped). Admin: `asset list`, `asset <name> [n] [size]`, `tree <name>`, `rescenery` |
| Mouse | `CameraLock` is the only code that sets `MouseBehavior`; aiming asks through `AimController.IsAiming()` |
| Animals | Brains sleep when no player is within `Config.Gathering.AnimalWakeRange` (keep it above the sight ranges) |

The README's "How the code is laid out" section has one line per file.

## What has shipped (PRs 1 to 19)

| PR | What |
| --- | --- |
| 1 | Admin cheat console |
| 2, 6, 10, 15, 16 | Combat: thrusts, throws, recoil, visible arrows, aim down sights, iron sights, falloff, weapon sounds, reloads, bow aim view, 4-shot shotgun, explosion sound |
| 3, 4, 5 | Big terrain map from the place owner's biome sketch, spawn areas, Meat and Hide, powder wagons, edit-mode map build |
| 7, 12, 18 | Inventory (B) and map (M) screens, HUD cleanup, Store/Drop, small prompts, camera follows mouse |
| 8, 11, 14 | Pickaxe, river gold, land claims, gold mining strikes, mines at the diggings, wider river, raised railway, gold moved south-west |
| 9, 13, 17 | Faster walking, 4 horse tiers with health and animations, bot outfits, mounted lawmen, train robbery wanted, real deer and buffalo, roaming bandits |
| 19 | Powder-keg barrels, 7-car train with ladders, Sweetwater Lake with jetty, horse-drawn wagons |
| 24 | Map grown to 4,080 studs, Lumber: chop trees with an axe (stumps, regrow), fallen trees in desert and sagebrush, progress bar for actions over 2 s |
| (town batch) | Trading Post rebuilt as a western main street: 17 enterable buildings (saloon, general store, auction house, stable with horse buying and selling are furnished; the rest are placeholder shops), boardwalks, arches; safe zone 140 studs; pickaxe counter, horse trader and bounty board moved inside/beside the buildings; `town` and `traderspots` admin commands |
| 25, 26 | Toll booths (Outlaws, sites by both wagon trails), game traps (rabbits processed with a knife), mines making pay dirt, the dirt processor add-on, one shared upkeep/repair/storage system with offline catch-up; replaced the old collectors and gold-making mines |
| (coastal batch) | Second map, **Coastal**, from the place owner's draft 3: sea west and south, islands, wharves (Port Landing is a safe zone), creeks, swamp pools, Hill Country, Wheat Sea, new faction homes, North wagon trail, no Eagle Rock Mine; switch with the Workspace attribute `MapLayout`; `mapinfo` admin command; saved bases re-placed on the other map |
| 28 | Map grown to 4,500 studs; faction areas extended to the place owner's lines (`Extend` polygons in `Config.Factions`, map screen tints them); 4 bandit camps moved to the place owner's spots; 8 fixed gold rocks (`Config.Gathering.GoldRockSpots`); 2 lone mountain mines up ravines (`Lone = true` in `Config.Mines.Areas`); toll booth sites on the East trail only (`Config.Properties.TollBooth.Routes`); property numbers confirmed (grace-period starting supplies above the cap, mine repairs) |
| (horizon) | Backdrop past the coastal map's edges: endless sea, forest past the north mountains, desert past the east edge, blended corners |
| (coastal fixes 2) | North wagon trail runs beside the railway through a wider mountain pass (`FollowRailway` on the route); creeks meander; Estuary Diggings moved north onto the prairie (touching the badlands and the swamp); no wheat in the swamp; Smuggler's Cove rebuilt as a rock-ringed bay with a narrow channel to the sea and a slot through the rocks from the land (`CoastalShapes` `C.Cove`) |
| (edges, fly, creek, Braves) | Edge walls fixed on both maps: Roblox caps a part at 2,048 studs, so the old one-part-per-side walls left the corners open. Now a row of pieces per side running past the corners, in a Persistent `EdgeWalls` model (`Config.Map.EdgeWalls`, kept maps swap them by themselves when its Version changes), plus server `EdgeGuard` that puts anyone past the edge or under the map back inside (`Config.Map.EdgeGuard`). Admin `fly` closes the console (it kept the command bar focused, which swallowed WASD/Space/Shift). Coastal Cedar Creek now starts in Cedar Inlet (upper reach built separately so the lower creek is unchanged); coastal LayoutVersion 3. Warriors renamed **Braves** for players (DisplayName, AreaName "Braves' Lands", team names, admin commands take `braves`); the id in code and saves is still `Warriors` |
| (terrain elevation) | Coastal hills and valleys (the place owner's 12 ideas): new `Relief.luau` adds a lift per biome (heights blurred on a 32-stud grid, Red Rock Plateau, north/east tilt, valleys cut down to water, foothills, ridges, swells, washes, dunes, gulches; numbers in `C.Relief`). `Landscape.Level` / `FlatTargets` flatten spots, lanes, roads and rail to their own heights (each spot pad at the local height, `Follow` lanes keep the ground). Railway is graded (`Landscape.RailwayY`, `Railway3D`, max 2.5%); roads are graded lines (`Landscape.RoadLines`, max 8%) built as road parts. `Landscape.SurfaceAt` for anything placed at a spot. Steep slopes paint rock. Biome materials: prairie Grass (blades), forest/spruce LeafyGrass. Landmarks Sweetwater Bluffs, Coyote Canyon, Red Rock Plateau. Classic unchanged (Relief is nil there). Coastal LayoutVersion 4 |
| (fences and hay) | The place owner's fences, hay wagon and hay bales (`Server/Props`, `Config.Assets.Farm`, aliases in `Shared/Assets`; one bale copied out of the wagon by `Assets.FindBale`). Farmsteads and wheat hay on both maps, Settler barns/picket runs, Braves' stick-fence pen, Outlaw shack fences, town hay piles, tier 7 base fences per faction (old palisade when the models are missing). SceneryVersion 3 |
| (wheat sea, rope bridges) | Coastal Wheat Sea moved up onto the high ground (region ends at the crest above the lake and river) and given golden-brown LeafyGrass; woods now share Grass (blades) with the prairie. Wheat grows on grazing ground and stampede lanes (`Landscape.PlantClearance`, `Grazing` flag on herd spots and stampede lanes). 8 rope bridges over badland gulches (`C.RopeBridges`, MapBuilder `buildRopeBridge`, admin `tp ropebridgeN`). Coastal LayoutVersion 5 |
| (biome moves) | Coastal desert pulled back east (`DESERT` line), sagebrush is now everything east of the `SAGEBRUSH` line up to the desert (a band from the badlands to the mountains east of the lake), prairie west of it (town is on prairie). Wheat Sea moved west to straddle the river below the lake (river unchanged), table height 18. `C.Relief.HighPrairieMaxZ` keeps the raised east-bank prairie north of town only. Coastal LayoutVersion 6 |
| (Blender guns) | Six guns built in Blender (`assets/guns`, scripts in `assets/guns/source`): Single Action (replaces the six-shooter; id still `SixShooter`, hammer-cocking wait via `Cooldown` 0.6), LeMat (5 pellets, tight spread, earlier falloff), Dragoon (heavy, slow), Winchester (lever action, rigged in Blender with `Fire` and `LeverReload` animations; in game the same moves are done in code), Sharps and Rolling Block (snipers, one shot then reload, `Attachments = { "Scope" }` and a `ScopeMount` spot for later). `Config.Weapons[...].Model` points at `GunModels`; WeaponLooks builds the frame from it (grip at the origin, sights where the model's are, an invisible Motor6D joint at each moving part's pivot) and `FitGun` turns, scales and welds the store model on (moving parts welded to their joints). `Action` (Hammer, Lever, FallingBlock, RollingBlock) drives CombatAnimation. Skins: tiers 1-3 per gun (`Config.Assets.GunSkins.Images`, TextureID swap), player attribute `SkinTier_<weapon>`, admin `gunskin`. Weapons menu scrolls now |


Supply wagons: two routes (`Config.Wagons.Routes`, east and west), random load of
gunpowder and **Metal** (Outlaw secondary, `Secondary = true` in `Config.ResourceInfo`,
so bandits and random loot never drop it), raids take from the load, killing the
guard breaks the wagon down for looting. Settlers (gold) and Braves (hide)
can trade with wagons (`Config.Wagons.Trade`, client `WagonTradeUi`, remote
`WagonTrade`); the wagon stops while anyone trades. Settlers can't raid or shoot
guards; Braves who raid or shoot a wagon they traded with become wanted
(`WagonService.Betrayed`). Raids take 2-4 gunpowder and 1-2 metal; paid gold and
hide sit in the wagon's load and drop when it's looted.

Base tiers 1 to 8 (`Config.Bases.Tiers`, `BaseService`, looks in `BaseModels`):
costs double each tier (about 75 hours to max), perks per tier, property gates
(`RequiresBaseTier` in `Config.Properties`), stash with per-tier caps and weapon
slots (client `StashUi`, remote `StashAction`), meat and lumber upkeep from tier 4,
bigger land claims for sale at the claim sign, tier 8 capstones (Braves corral in
`HorseService`, Settlers second dirt processor, Outlaws hideout in `LawService`), and
base raiding (dynamite busts, looting, repairs, offline caps; offline bases stay on
the server where the owner left and loot is written into their save). Design doc:
"Rob West base tiers: pricing and progression".

Not built yet: NPC traders, building inside land claims, offline bases showing up
on servers other than the one the owner left.

Town: each town building has a `TraderSpot` part (tagged `TraderSpot`, behind its counter) waiting for an NPC trader; `Town.TraderSpot(building)` gives the CFrame. Auctions are not built yet.

Store models (PR after 33): MapBuilder makes **no trees** any more (only the place owner's hand-placed
Workspace > ChoppableTrees, so lumber comes from those) and no rocks, grass, sagebrush or
block cacti; scenery is cactus models, the desert rock (sparingly), tumbleweeds and wheat
patches. Animals, horses, Braves' teepees (tiers 2/4/6/8), campfires, dynamite, pickaxe and
gun skins use the models. Mesh animals and horses keep an invisible `Body` box for the game
logic; `HorseAnimation` drives Bones or Motor6Ds through the `Rig` map. The deer isn't rigged
yet. Guns keep their block frame invisible (grip, sights, joints) with the skin stretched
over it. New weapon: `DoubleBarrel` (2 shots, 7 pellets). The wagon's draft horse is still blocks.
Horse skins: one image per breed in `assets/horse-skins` (bay Common, dun Mustang, black
Quarter Horse with blaze, leopard Appaloosa), repainted from the store horse's own photo
layout. Upload them and paste the ids into `Skin` in `Config.Horses.Breeds`; `HorseService`
puts them on every part (empty = original photo).

Store models round 2: the place owner's tree models (grey pines 1-5, red pines 1-6, birches, spruces,
prairie oak...) are collected from Workspace > ChoppableTrees into Assets too. MapBuilder
plants the forest (`Config.Assets.Scenery.Forest`, jittered grid, clearings, avoids
`Landscape.ForestTrails` which are painted to Ground terrain) and prairie oaks/spruces
(biome mix entries with `Tree = true`); every placed tree gets measured
(`TreeShape.Measure`, shared with LumberService), tagged choppable, and an invisible
trunk `Collider` (canopy doesn't collide). One `WheatField`. Faction border markers are
themed models along the real area edge (grid scan of `Landscape.FactionAt`,
`Config.Map.BorderMarkerSpacing`). Land claims are hexagons (`Zones.InHex`,
`Zones.HexesOverlap`; ClaimRadius = centre to corner). Braves' bases show one teepee
(`Config.Bases.WarriorTeepees`). Gun skins line their barrel top (`SightLine`) up with
the block gun's front-sight base; `Config.Assets.ShowSights` keeps the rifle's iron
sights visible; ADS puts the eye on the line over the sight tops. HorseAnimation keeps
retrying a model until its rig has streamed in, and animal/horse models stream Atomic.
`MapBuilder.RefreshScenery()` / admin `rescenery` swap scenery on a kept map.

## Open ideas (not approved yet)

- **Secondary resources.** **Metal** (Outlaw secondary, from supply wagons) and
  **Lumber** (Settler secondary) are now spent on toll booths, game traps, mines,
  repairs and the dirt processor. Later: fences, bridges and buildings. Confirm
  with the place owner before wiring new costs.
- **Property numbers are confirmed by the place owner** (Dec 2026). Starting supplies may be
  above what a property holds on purpose (a grace period): toll booth tier 1
  holds 25 meat, starts with 50; mine shaft holds 125 gunpowder, starts with 400.
  Mines repair every 5 days (pit, 10 Gold 5 Lumber) / 7 days (shaft, 20 Gold 5 Lumber).
- **Map size.** The map is 4,500 studs across (`MAP_SCALE = 4500 / 2400` in
  `Config.luau`, layout on a ±1200 grid). Keep the size a multiple of 180
  (`CHUNK` in MapBuilder). Suggested performance tweaks: `StreamOutBehavior =
  Opportunistic`, no shadows on small scenery, and Atomic streaming for the
  train, horses and wagons. Not approved yet.
- **Drawing the world map.** A labelled PNG of the map can be drawn from the
  real Config and Landscape code by running the shared modules under Lune
  (stub `game`, `script` and `Random`), dumping positions to JSON and drawing
  them with Python/PIL. The place owner marks it up and sends it back; positions read off
  it are converted to the ±1200 layout grid (divide studs by the map scale).

## Two maps (Classic and Coastal)

The Workspace attribute **`MapLayout`** picks the map: missing or `Classic` is the
original 4,500-stud map, `Coastal` is the map from the place owner's draft 3 coastal picture
(5,040 x 5,760 studs, sea on the west and south). Config reads it once when it's
first required, so after changing it Studio must reopen the place before
`Rebuild()`. Admin `mapinfo` says which map is running.

- **Config:** everything shared sits in the normal tables; the `if COASTAL then`
  block at the end overrides what differs (bounds, faction centres and `Extend`
  outlines, mines, gold rocks, depots, herds, bandit camps, wagon routes, safe
  zones, wharves, scenery mixes).
- **Shapes:** `CoastalShapes.luau` returns the coastal coast, islands, reefs,
  biomes, river, lake, creeks, swamp pools, hills, mountains, rocks, railway and
  landmarks. `Landscape` swaps those in when coastal, so every service keeps
  calling `Landscape` as before.
- **Map-wide code must not assume a square map centred on 0.** Use
  `Config.Map.Bounds`, `Landscape.InBounds(x, z, margin)` and
  `Landscape.RandomPoint(rng, margin)` instead of `GroundSize`. Use
  `Landscape.WaterDistance` (includes sea, creeks and pools) and
  `Landscape.SeaDistance` to keep things out of water; `Landscape.HasSea` is
  true on the coastal map.
- **Safe zones:** `Config.Map.SafeZones` (Port Landing on the coast) count as
  town for `Zones.IsInTown`.
- **Wagon routes** can have a `Via` list of waypoints, or `FollowRailway`
  (the coastal North trail), which has Landscape work out Start and Via a set
  distance beside the railway; `Landscape.RoutePath(route)` gives the legs.
- **Saved bases** remember their map (`Layout` in the save); joining the other map
  asks the player to place their base again and keeps everything else.
- **Past the edges** (`HorizonBuilder`, numbers in `Config.Map.Horizon`, coastal
  only): flat sea and ground slabs, rounded crowns, dunes, mesas, edge slopes
  where the terrain is cut off high, and seam pieces where backdrops meet. One
  Persistent-streaming Model (`Map > Horizon`, about 900 parts, no collision,
  touch, raycasts or shadows). It reads what's past each edge from the terrain
  itself, so it follows coast changes. Kept maps get it by themselves when
  `Horizon.Version` changes; admin `horizon` / `horizon off`.
- **Hills and valleys** (`Relief.luau`, coastal only, `Landscape.Relief` is nil
  on Classic): `Relief.Lift(x, z)` gives the lift and the base height before the
  biome shapes. `Landscape.HeightAt` adds the lift, then `Landscape.Level` pulls
  it to the flat targets (spots, lanes, graded roads and rail). Anything placed
  at a fixed spot must use `Landscape.SurfaceAt(spot)` (or `HeightAt`), not
  Y = 0. Water stays at one level, so valleys always come down to the banks.
  Player bases aren't levelled; a base on a slope can sit a little uneven.
- **Not built yet on the coast:** boats, fishing, a rail spur to Port Landing,
  anything to do on the islands besides walking about.
- **Checking it:** a Lune harness (run the shared modules with stubbed `game`,
  `script` and `Workspace`) can load either layout, check every fixed spot is on
  dry land and off the roads, and dump terrain columns to compare the Classic
  map before and after a change. The Classic map was unchanged by this batch.

## Tips for keeping usage down

- Start each batch in a fresh thread; read this file and only the files the
  batch touches.
- Don't render preview images unless the place owner asks.
- When a batch ships, update this file (shipped table and open ideas) in the
  same PR.
