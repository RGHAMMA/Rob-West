# Rob West

A western faction game for Roblox. Pick a side (Warriors, Settlers or Outlaws),
gather your faction's resource, and trade or fight for the other two so you can
build up your base.

This is the **first playable slice**: everything is made of simple placeholder
blocks so the game loop can be tested before real art goes in.

## What's in this slice

| Feature | How it works right now |
| --- | --- |
| **Map** | Three faction areas around a central no-man's-land, with a neutral Trading Post town in the middle (no fighting there). Warrior Lands to the north, Settler Valley to the south-west, Outlaw Badlands to the south-east. The ground is Roblox terrain with hills, and the map ends in high hills instead of a flat edge. |
| **Biomes and landmarks** | No-man's-land has four related biomes (the on-screen area label tells you which one you're in): **Painted Desert** around town and to the south, **Sagebrush Flats** between the roads, **Sweetwater Prairie** to the west with the **Sweetwater River** coming out of a canyon and running into **Sweetwater Lake**, and **Red Rock Badlands** to the north-east with **Devil's Tower**, the **Twin Buttes**, **Broken Mesa** and the ghost town. More landmarks: **Table Mesa**, **Sentinel Rock**, **Lookout Butte**, **Red Spires**, **Buffalo Hills** and the **Sand Hills**. The railway crosses the river on a trestle, and there are two footbridges; otherwise you swim. Groves, boulder piles, barns and rock spires break up the long sight lines. All the shapes are in [`src/shared/Landscape.luau`](src/shared/Landscape.luau). |
| **Picking a faction** | A menu appears when you join. A faction that already has 2 more players than the smallest one is greyed out. The smallest faction gets +25% gathering. |
| **Gold** (Settlers) | Walk up to a gold rock and hold **E** (or hold the button on a phone). |
| **Gunpowder** (Outlaws) | Hold **E** on a supply wagon to raid it. |
| **Game** (Warriors) | Deer wander the Warrior Lands. Shoot or stab them. |
| **Rich nodes** | No-man's-land has a gold vein near the Settlers, a buffalo herd near the Warriors, and powder depots. They give double. |
| **Base** | Press **Place Tent** (Settlers), **Place Brush shelter** (Warriors) or **Place Bedroll camp** (Outlaws) while standing in your own area. You respawn there from then on. **Upgrade** to tier 2 costs 10 Gold, 10 Game and 10 Gunpowder, so you have to trade or fight. Tier 2 heals you faster near your base. |
| **Combat** | Everyone gets a knife plus a bow (Warriors) or a six-shooter (Settlers, Outlaws). Click or tap to attack: the knife and spear thrust, the tomahawk and axe chop, and guns kick with recoil. No friendly fire. Defenders take 15% less damage at home. Warriors hit harder in melee. Killing someone drops their loot bag (see below). |
| **Trading** | Walk up to another player and press **T** (or tap **Trade**). Both sides set what they give; the trade only happens when both press **Ready**. Changing an offer un-readies both players. |
| **Collectors** | Walk up to a gold rock or a game trail (marked with antlers in the Warrior Lands) and hold **F** to place a collector for 25 of each resource. It fills up over time; walk up and press **E** to collect. Outlaws build a **toll booth** for gunpowder with the button on the right. Max 3 per player. |
| **Dynamite** | If you carry dynamite, hold **E** on another faction's collector to plant it. After 4 seconds it blows up: it's wrecked, you take half of what it stored, and anyone within about 14 studs gets hurt (you too, so run!). Settler collectors need 2 sticks. Anyone except the owner can wreck collectors on the rich nodes in no-man's-land. The owner can **Repair** a wreck for 25% of the cost. (Dynamite can't be earned yet. It will come from the Nitro Express train.) |
| **Horses** | Wild horses roam the **Wild Horse Plains** in no-man's-land, just south-west of the Warrior Lands. Hold **E** to tame one (Warriors are faster and almost always succeed). The **Horse Trader** stall in the Trading Post sells common horses and mustangs; the rare Appaloosa is wild-only. Hold **E** on your horse to ride; you can shoot and stab while riding. Use the button on the left to **Dismount** or **Whistle** your horse over. Hold **F** on someone else's unattended horse to steal it (Outlaws are faster). Horses can be shot by other factions and come back at your base after a minute. |
| **Nitro Express** | Every hour (every 3 minutes in Studio, first one 45 seconds after you press Play) a train leaves the station south of town and does one loop of the railway through all three faction areas. The countdown is at the top of the screen. Guards on the flatcars shoot anyone close. Take them all out, then hold **E** on the safe in the last car to grab a vial of nitroglycerin (3 per train). Carrying nitro slows you down; if you get shot or land a hard fall, it blows up. Knife a carrier down to take their vials. Use the **Craft dynamite** button to turn 1 nitro + 5 gunpowder into 2 dynamite. |
| **Wanted and lawmen** | Blowing up a collector or stealing a horse makes you **wanted**: a red banner appears and lawmen spawn out of sight and hunt you. Get home to your base (or your faction camp if you have no base) and a 10-minute timer starts; when it ends you're in the clear. Never going home clears it after 25 minutes, and dying clears it straight away. Lawmen won't shoot you inside your base unless you shoot them from there. Take them down and more arrive a minute later. |
| **Saving** | Your faction, resources, dynamite, base (spot and tier) and horse are saved, and loaded again next time you join. Collectors come back as free collectors to place again. Returning players skip the faction menu. Nitro and wanted status aren't saved. |
| **More weapons** | Open the **Weapons** menu (button on the left) to craft your faction's weapons with all three resources. Warriors: tomahawk, spear, rifle. Settlers: axe, rifle. Outlaws: shotgun, rifle. The rifle needs a tier 2 base, and upgrading to tier 2 gives your faction's signature weapon (tomahawk, axe or shotgun) free. Tomahawks and spears can be thrown with their own button: **Q** on a keyboard, the **Throw** button on a phone, or **B** on a controller. You see it fly, and it comes back to your hand after a couple of seconds. Crafted weapons are saved. |
| **Loot bags** | When anyone goes down, a bag drops where they fell with 20% of their resources and all their crafted weapons (starter weapons never drop). Anyone can hold **E** to pick it up and use the weapons, whatever their faction. Bags vanish after 2 minutes. |
| **Bots** | Each faction is topped up with bots until it has 10 (real players + bots), up to 30 bots per server. They're named **Deputy** (Settlers) or **Drifter** (Warriors and Outlaws) and marked "(bot)". They wander their own area, shoot enemies who come close, rush to defend their faction's collectors, and some head out to fight the train guards when the Nitro Express runs. They're a bit weaker than players, drop a small bag of their faction's resource, and never drop weapons. When a real player joins a faction, one of its bots walks off and vanishes out of sight. |
| **Supply wagons** | Covered gunpowder wagons roll along the road between the Trading Post and the Outlaw Badlands (one every minute, up to 2 at a time). Hold **E** on one to raid a crate of gunpowder (3 crates per wagon). No raiding inside town. |
| **Powder depots** | Five small depots scattered around no-man's-land give 1 gunpowder per grab. |
| **Bandit camps** | Three camps in no-man's-land, each with 3 bandits who shoot anyone close (they don't chase). Each bandit drops a small bag of a random resource. A cleared camp fills up again after 2 minutes. |
| **Ghost town** | An abandoned town and mine in the far north-east corner of no-man's-land, haunted by 4 tough ghost outlaws. Clear them, then hold **E** on the strongbox at the mine entrance for 8 of each resource, with a 15% chance of the rare **Ghost Lantern** (a glowing lantern on your hip, saved forever). The ghosts and strongbox come back after 2 minutes. |
| **Bounty board** | Walk up to the board in the Trading Post and hold **E** to see jobs: hunt a wanted player, escort a supply wagon, or clear a bandit camp. One job at a time; each pays all three resources. |
| **Weekly events** | Each week features one event: **Gold Rush** (gold counts double and rich gold rocks pop up in no-man's-land), **Stampede** (buffalo herds charge across no-man's-land; they trample you but give lots of Game) or **Dust Storm** (thick dust, you can barely see). During its week the event runs every 20 minutes for 5 minutes. In Studio the first one starts a minute after Play; set `Config.Events.ForceEvent` (for example to `"Stampede"`) to choose which. |
| **Server** | StreamingEnabled is on. |

Not in this slice yet (planned next): NPC traders, and base tiers 3 to 8.

All the numbers (damage, costs, how many nodes, etc.) are in
[`src/shared/Config.luau`](src/shared/Config.luau), so they're easy to tweak.

## Admin console (for testing)

A cheat console for testing. It only works in Roblox Studio. In a live game
it's switched off unless you set `Config.Admin.AllowInLiveGames = true`, and
then only the place's owner and the user IDs in `Config.Admin.UserIds` get it.
Every command is checked on the server.

- **Open it:** press **`** (the key left of 1) or click **Admin** at the top left.
- **Buttons:** four tabs. **Spawn** (resources, dynamite, nitro, every weapon one
  by one, target dummies to practise on, horses, bots, bandits, ghosts, lawmen,
  animals, gold rocks, loot bags), **Travel** (every
  town and landmark, other players, Ctrl+click teleport), **Me** (fly, noclip, god
  mode, heal, speed, switch faction) and **World** (start the train, a supply wagon
  or an event now, refill camps, day/night).
- **Command bar:** type a command and press Enter; Up/Down repeats old ones.
  `help` lists them all. A few examples:
  `give all 500`, `give dynamite 10`, `weapon rifle`, `weapon tomahawk`, `dummy 3`, `horse mustang`,
  `bot outlaws 5`, `bandit 4`, `animal buffalo 3`, `tp ghosttown`, `tp camp2`,
  `tp <player>`, `bring <player>`, `fly 150`, `speed 3`, `god`, `event stampede`,
  `train`, `clear` (removes everything you spawned).
- **Flying:** WASD (or the thumbstick) moves where the camera looks, Space goes up,
  Shift goes down.
- **Map landmarks:** the Travel tab also has each biome (Painted Desert, Sagebrush
  Flats, Prairie, Badlands), Devil's Tower and the other buttes and mesas (you
  land on top), the river canyon, the rail bridge and the lake. `tp devilstower`
  works too.

## How to try it in Roblox Studio

You only need to do steps 1 to 3 once.

### 1. Get the code onto your computer
1. Install **GitHub Desktop** from <https://desktop.github.com> and sign in.
2. Choose **File > Clone repository**, pick **RGHAMMA/Rob-West**, and click **Clone**.
3. If this work hasn't been merged yet, use the **Current branch** menu at the top
   and pick `claude/project-thread-5wa89d`.

### 2. Install Rojo (the tool that copies the code into Studio)
1. Install **Visual Studio Code** from <https://code.visualstudio.com>.
2. In VS Code, click the **Extensions** icon on the left (four squares), search for
   **Rojo**, and install **"Rojo - Roblox Studio Sync"**.
3. In VS Code choose **File > Open Folder** and open the `Rob-West` folder.
4. Click **Rojo** in the bottom status bar (or press Ctrl+Shift+P / Cmd+Shift+P
   and type `Rojo: Open menu`). If it offers to install Rojo, say yes.
5. In that menu click **Install Roblox Studio plugin**.

### 3. Open Roblox Studio
1. Open Roblox Studio and start a new **Baseplate** place.
   (The game removes the grey baseplate and the default spawn by itself.)
2. Save it somewhere, for example as `RobWest.rbxl`.

### 4. Every time you want to test
1. In VS Code open the Rojo menu and click **default.project.json** to start syncing.
2. In Studio, open the **Plugins** tab, click **Rojo**, then **Connect**.
   The scripts now appear in Studio and update live when the code changes.
3. Press **Play** (F5).

### Seeing and editing the map in Studio (no coding)
The map is made by a script, so at first Studio only shows an empty grey tile
until you press Play. To turn it into real parts you can move and decorate:

1. Connect Rojo (step 4 above) so the scripts are in Studio.
2. On the **View** tab, click **Command Bar**. A text box opens at the bottom.
3. Paste this line into it and press **Enter**:
   ```
   require(game.ServerScriptService.Server.MapBuilder).Build()
   ```
4. The whole map appears in the **Workspace > Map** folder. Press **Ctrl+S**
   (Cmd+S on Mac) to save it into your place file.

You only do this once. From then on the game uses your saved map exactly as you
leave it. You can move, recolour, delete or add parts, and drop in models from
the Toolbox. Some things to know:
- Gold rocks, wagons and deer still appear when the game starts, because the
  scripts spawn them.
- The game decides where each faction's land is from the numbers in
  `Config.Map`, and where the hills, rocks and river are from
  `src/shared/Landscape.luau`, not from the parts or terrain. Decorating is
  fine, but if you move a whole faction area or a hill, ask for those to be
  changed to match.
- To start over with a fresh map (for example after the map layout changes),
  delete the **Map** folder, then run `workspace.Terrain:Clear()` in the Command
  Bar to clear the old terrain, and run the Command Bar line again. If you never saved a
  built map, there's nothing to do: the new map builds itself when you press Play.

### Turning on saving in Studio
Saving uses Roblox DataStores, which Studio blocks until you allow it:
1. Publish the place once (**File > Publish to Roblox**) if you haven't yet.
2. On the **Home** tab click **Game Settings**, then **Security**.
3. Turn on **Enable Studio Access to API Services** and click **Save**.

Without this the game still runs; it just doesn't save, and the Output window says so.

### Robux collectors (optional)
The design lets players buy collectors with Robux. To switch that on, create a
Developer Product in the Creator Dashboard (your experience > Monetization >
Developer Products), then put its ID in `Config.Collectors.RobuxProductId`.
Robux collectors repair for free after 10 minutes but are no harder to destroy.

### Testing trading or fighting with two players
In Studio, open the **Test** tab, set the player count to **2** next to
**Clients and Servers**, and click **Start**. Two game windows open. Pick
different factions and walk them up to each other.

When you press Play in Studio you start with 60 of each resource and 3 dynamite,
so you can try upgrades, collectors and trading straight away. In a real server everyone starts at 0.
(Change this in `Config.StudioStartingResources`.)

### Setting the server size to 45
Server size isn't stored in the code. After you publish the place, go to the
Creator Dashboard, open the experience, then **Places > (your place) > Configure
place** (or **Server fill** settings) and set **Server size** to 45.

## How the code is laid out

```
default.project.json   Tells Rojo where each folder goes in Studio
src/shared/            ReplicatedStorage.Shared   (used by server and client)
  Config.luau            all tunable numbers
  Landscape.luau         biomes, hills, buttes, the river and lake (map shape)
  Zones.luau             which area a position is in
  Rules.luau             faction population balancing
  WeaponLooks.luau       weapon shapes, grips and which attack move each uses
src/server/            ServerScriptService.Server
  Main.server.luau       starts everything, handles joining and respawning
  MapBuilder.luau        builds the placeholder map
  FactionService.luau    teams and the faction choice
  ResourceService.luau   gold rocks, powder wagons, deer and buffalo
  BaseService.luau       placing and upgrading bases
  CombatService.luau     melee, gun and thrown-weapon hits
  TradeService.luau      player-to-player trading
  CollectorService.luau  collectors, toll booths, dynamite, wreckage and repair
  HorseService.luau      wild horses, taming, the horse trader, riding, stealing
  FilteredPrompt.luau    prompts that only certain players see
  TrainService.luau      the railway, the Nitro Express, its guards and safe
  NitroService.luau      carrying nitroglycerin, blowing up, crafting dynamite
  LawService.luau        wanted level and lawmen
  SaveService.luau       saving and loading player progress
  LootService.luau       loot bags dropped when players go down
  BotService.luau        faction bots
  WagonService.luau      moving gunpowder supply wagons
  BanditService.luau     bandit camps
  NpcGun.luau            shooting for bandits
  GhostTownService.luau  the ghost town, its ghost gang and strongbox
  CosmeticService.luau   cosmetic items (Ghost Lantern)
  BountyService.luau     bounty board jobs
  EventService.luau      weekly events
  WeaponService.luau     builds the weapon tools, owned weapons, crafting
  Inventory.luau         Gold / Game / Gunpowder per player
src/client/            StarterPlayerScripts.Client
  Main.client.luau       starts the interface
  Hud.luau               resource bar, area name, base button, messages
  FactionPicker.luau     the faction menu
  TradeUi.luau           trade prompts and trade window
  WeaponController.luau  attack and Throw buttons, sends attacks to the server
  CombatAnimation.luau   knife/spear thrusts, chops, throws, gun recoil (in code)
  Effects.luau           tracers, hit marker, thrown weapons in flight
  PromptFilter.luau      shows each player only the prompts meant for them
  HorseControls.luau     riding pose, Dismount and Whistle buttons
  WeaponsMenu.luau       the weapon crafting menu
  BountyBoard.luau       the bounty board jobs window
```

The server does all the checking (damage, costs, trades), so a hacked
client can't give itself resources.
