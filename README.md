# Rob West

A western faction game for Roblox. Pick a side (Warriors, Settlers or Outlaws),
gather your faction's resource, and trade or fight for the other two so you can
build up your base.

This is the **first playable slice**: everything is made of simple placeholder
blocks so the game loop can be tested before real art goes in.

**Starting a new thread?** Read [`docs/HANDOFF.md`](docs/HANDOFF.md) first: rules,
workflow, code map, what's shipped and open ideas in one short page.

## What's in this slice

| Feature | How it works right now |
| --- | --- |
| **Map** | A big map (4080 studs across) drawn from Roy's biome sketch. Mountains run along the north and north-east edges, a big pine forest fills the north-west, the prairie covers the west and middle on both sides of the river, a sagebrush band runs down the middle, the badlands are in the south-east and the desert in the east. The neutral Trading Post town is in the middle (no fighting there). Each faction has a spawn area inside its biome with an organic (not round) shape, marked by boundary posts with banners in the faction colour: **Warriors** in the forest by the north-west edge, **Settlers** on the prairie south of the river (it runs right up to the bank and takes in part of the small south-west forest), **Outlaws** in the badlands by the south-east edge, next to the desert. The ground is Roblox terrain with hills, and the map ends in high hills and mountains instead of a flat edge. |
| **Biomes and landmarks** | The area name pops up for 7 seconds whenever you walk into a new area, then fades. The **Sweetwater River** starts at **Sweetwater Lake** below the mountains (a big lobed lake with a plank jetty on its south-east shore, ready for fishing later) as a narrow stream and widens as it runs south-west past Settler Valley, ending five times as wide at the **River Mouth** on the west edge. Landmarks: **Devil's Tower**, the **Twin Buttes**, **Broken Mesa**, **Table Mesa**, **Sentinel Rock**, **Lookout Butte**, **Red Spires**, **Buffalo Hills**, the **Sand Hills** and the **Mountain Pass** where the railway comes in. The railway crosses the river on a trestle, roads cross on bridges, and there are three footbridges; otherwise you swim. Groves, boulder piles, barns and rock spires break up the long sight lines. All the shapes are in [`src/shared/Landscape.luau`](src/shared/Landscape.luau). |
| **Inventory and map** | Press **Inventory** on the right (or **B**) to see your hotbar and your inventory, with damage and range, and how much Gold, Meat, Hide, Gunpowder, Metal, Lumber, dynamite and nitro you have. **Hold** takes a weapon out, **Store** moves it off the hotbar into your inventory, **To hotbar** moves it back, and **Drop** leaves it in a loot bag anyone can pick up (starter weapons can be stored but not dropped). Resources drop 5 at a time. Press **Map** (or **M**) for the map of the frontier, with an arrow for you, dots for your faction mates and a star for your base. Inventory, Map and the base button are stacked on the right; **Place** only shows inside your faction's area. |
| **Camera and mouse** | On PC the camera follows the mouse and the cursor sits in the middle as your aim. The cursor comes back on its own when a menu is open; press **Alt** to free it (e.g. to click a button on the side) and **Alt** again to lock it. The cursor hides when it isn't in use: locked in the middle with empty hands it's hidden, holding a weapon or tool it shows as your aim point (the sight dot replaces it while aiming), and a freed cursor hides after 3 seconds without moving and comes back when you move the mouse. Phones and gamepads work as before. Action prompts ("Hold E...") are small see-through pills. |
| **Picking a faction** | A menu appears when you join. A faction that already has 2 more players than the smallest one is greyed out. The smallest faction gets +25% gathering. |
| **Gold** (Settlers) | **Gold rocks:** you need a **pickaxe**. Settlers start with one; everyone else buys one for 10 Gold at the counter in front of the General Store. Press **E** on a rock and your character pulls out the pickaxe and keeps striking it. Each strike (every 1.2 seconds) gives 1 gold, and a rock holds 100 gold, so a full rock takes 2 minutes (rich rocks on the gold vein give 2 per strike, so 1 minute). Walk away or put the pickaxe away to stop. A mined-out rock fills up again an hour later. Gold rocks are only in the south-west quarter of the map: along the south bank of the river there, a few in Settler Valley, and the rich vein. **Gold pieces:** small glinting pieces at 100 spots along the whole river, about 60% on the riverbed and 40% on the muddy strip right at the water's edge (never out in the grass). Press **E** once and you kneel and pick it up (3 seconds, 1 gold); each spot gets a new piece 5 minutes later. **Mines:** see below. |
| **Gunpowder** (Outlaws) | Hold **E** on a pile of powder kegs (iron-hooped barrels with a red powder band and an "XXX POWDER" plate, stacked on a pallet) to take 5 gunpowder. That empties the pile: it vanishes, and 3 minutes later a new pile turns up somewhere else. Most kegs are in the badlands. You can also raid the supply wagons (see below). |
| **Metal** (Outlaw secondary) | Only comes from the supply wagons: raid a moving wagon (1 to 2 metal a raid), buy it from a wagon (Settlers and Warriors), or loot a broken-down one. It shows in your inventory and can be traded. It will be used later to build game trails and other items. |
| **Meat and Hide** (Warriors) | Deer (some bucks with antlers) live mostly in the forest, with some on the prairie and sagebrush flats. Big shaggy buffalo graze in herds mostly around Buffalo Hills, with a few smaller herds out on the prairie and sagebrush flats. Both walk, trot and stand on the real ground. They bolt when anyone who isn't a Warrior comes near (Warriors can walk right up), and every animal runs when it's hit, even by a Warrior. Deer run faster than a player on foot but slower than any horse; buffalo run a little slower than a player on foot. A shot buffalo has a 50% chance to turn and charge whoever hit it: each hit takes over a quarter of your health, so 4 hits kill you from full. It gives up after 10 seconds, and you can outrun it. Shoot or stab them: a deer drops 1 Meat and 1 Hide, a buffalo 2 Meat and 2 Hide. (Old saves turn Game into half Meat and half Hide, rounded up. Every old Game cost is now split the same way.) |
| **Lumber** | Every living tree (pines, cottonwoods, junipers, orchard trees) can be chopped if you own an **axe** (Settlers craft it, and get one free at base tier 2; anyone can loot one). Walk up to a tree and press **E**: your character pulls out the axe and swings at the trunk while wood chips fly, for **35 seconds**. Walk away or put the axe away to stop. The tree tips over, lies there a few seconds and goes, leaving a stump; it grows back **5 minutes** later. 1 lumber per tree. Most trees are in the forest; the prairie has a handful of groves and the odd tree by the river; the sagebrush flats have hardly any. **Fallen trees:** a few dead logs (about 10 on the whole map) lie in the desert and the sagebrush flats. No axe needed: press **E** and you bend down and lift the wood for **1 minute** (1 lumber). The log is used up and a new one turns up somewhere else 6 minutes later, so they get you started but you can't live off them. Lumber is saved like the other resources. |
| **Progress bar** | Anything that takes longer than 2 seconds shows a bar in the lower middle of the screen with what you're doing and the seconds left: chopping, gathering lumber, picking up gold pieces, mining a gold rock, and hold-to-use prompts such as cracking the train safe, taming or stealing a horse, opening the strongbox or jumping a mine claim. |
| **Rich nodes** | No-man's-land has a gold vein on the prairie south of the river (rich rocks, double gold per strike), rich game trails by the two buffalo herds, and powder depots in the badlands and desert. |
| **Base** | Press **Place Tent** (Settlers), **Place Brush shelter** (Warriors) or **Place Bedroll camp** (Outlaws) while standing in your own area. You respawn there from then on. **Upgrade** to tier 2 costs 10 Gold, 5 Meat, 5 Hide and 10 Gunpowder, so you have to trade or fight. Tier 2 heals you faster near your base. Your base also stakes out a **land claim**: a ring of flagged stakes (45 studs out) that nobody else's claim can overlap, so no one can build right next to you. Inside it, white pegs mark your smaller build area (for building later). Bigger claim tiers are set up in `Config.Bases.LandClaim` for selling later. |
| **Combat** | Everyone gets a knife plus a bow (Warriors) or a six-shooter (Settlers, Outlaws). The knife is a Bowie knife with a walnut grip, brass guard and pommel, and a steel blade with a bright edge. Click or tap to attack: the knife and spear thrust, the tomahawk and axe chop, guns kick with recoil, and the bow shoots arrows you can see fly. Hold **right-click** (L2 on a controller, the **Aim** button on a phone) to aim down the sights with a gun or bow: with a gun you look down its iron sights, with the bow it sits just right of centre, and your shots are tighter. Guns reload by themselves when empty (six-shooter after 6 shots, rifle after 5, shotgun after 4) or early with **R**; the rifle bolt and shotgun pump are worked between shots. Each weapon has its own sound (`src/shared/WeaponSounds.luau` lists the sound IDs if you want to swap one). The six-shooter and rifle lose damage gradually with distance (the rifle much further out); the shotgun and bow don't. No friendly fire. Defenders take 15% less damage at home. Warriors hit harder in melee. Killing someone drops their loot bag (see below). |
| **Trading** | Walk up to another player and press **T** (or tap **Trade**). Both sides set what they give; when both press **Ready** a 7-second countdown starts, and either player can press **Cancel** or **Not ready** to stop it before it goes through. Changing an offer un-readies both players. |
| **Collectors** | Walk up to a game trail (marked with antlers in the Warrior Lands) and hold **F** to place a collector for 25 of each resource. It fills up over time; walk up and press **E** to collect. Outlaws build a **toll booth** for gunpowder with the button on the right. Max 3 per player. |
| **Gold mines** | Passive gold comes from mines now, not collectors on gold rocks. Two patches of hill country near Settler Valley hold the **diggings**: the **North Diggings** just across the river from the Settler camp (6 mine plots), and the **South-East Diggings** out in the hills south-east of the valley (4 plots). The mines are cut into the slopes between the hills. Hold **E** on a plot's sign to buy it (50 Gold, 10 Meat, 10 Hide, 30 Gunpowder; up to 2 mines each). Your mine digs 1 gold every 6 seconds while you're in the server, up to 80; hold **E** at the sign to collect. Anyone from another faction can hold **F** at your mine for 8 seconds to **jump your claim** and take it over, with whatever gold is in it. Anyone can get there, but the Settlers live right next door. When you leave, your mine goes back up for sale and you get a free mine next time. Bases can't be placed over the diggings. |
| **Dynamite** | If you carry dynamite, hold **E** on another faction's collector to plant it. After 4 seconds it blows up: it's wrecked, you take half of what it stored, and anyone within about 14 studs gets hurt (you too, so run!). Settler collectors need 2 sticks. Anyone except the owner can wreck collectors on the rich nodes in no-man's-land. The owner can **Repair** a wreck for 25% of the cost. (Dynamite can't be earned yet. It will come from the Nitro Express train.) |
| **Horses** | Four breeds, slowest and commonest first: **Common horse** (1.5x walking speed), **Mustang** (2x), **Quarter Horse** (2.5x) and the rare **Appaloosa** (3x). Commons roam the whole prairie, mustangs only north of the river, quarter horses along the river and lake banks, and appaloosas only the prairie near the mountains. Hold **E** to tame one (Warriors are faster and almost always succeed). The **Horse Trader** stall in the Trading Post sells common horses and mustangs; the rarer breeds are wild-only. Hold **E** on your horse to ride: you sit astride it and it walks, trots and gallops with your speed. You can shoot and stab while riding. The **Dismount** / **Whistle for horse** button sits at the top of the right-hand button stack. On a keyboard, press **E** to get off; if an E prompt is showing while you ride (like "Climb aboard" on the train), E does that instead. Hold **F** on someone else's unattended horse to steal it (Outlaws are faster). Horses have big health pools (wild 250 to 600, tamed 400 to 1000, by breed), show their health when hurt, and owned horses heal slowly when left alone. Anyone can shoot wild horses; owned horses can be shot by other factions and come back at your base after a minute. |
| **Nitro Express** | Every hour (every 3 minutes in Studio, first one 45 seconds after you press Play) a train comes in through the mountain pass in the north, runs down the west side of the river, loops across it, stops by the station south of town and heads east into the desert. The track runs on a raised gravel embankment (3 studs, with sloped sides you can walk up) and crosses the river on a trestle. The countdown is the small pill at the top centre, next to the weekly event timer. The train has seven cars: the engine, the tender, a flatcar, the armoured **nitro car in the middle**, another flatcar, a boxcar and a caboose. Four guards are spread along it (on the tender, both flatcars and the caboose's back platform) and shoot anyone close. The engine cab and the caboose have **ladders on both sides**: run or ride alongside and press **E** ("Climb aboard") to climb on, straight off your horse if you're riding. Take the guards out, then hold **E** on the safe in the nitro car to grab a vial of nitroglycerin (3 per train). Carrying nitro slows you down; if you get shot or land a hard fall, it blows up. Knife a carrier down to take their vials. Use the **Craft dynamite** button to turn 1 nitro + 5 gunpowder into 2 dynamite. |
| **Wanted and lawmen** | Blowing up a collector, robbing the Nitro Express (cracking its safe) or stealing a horse makes you **wanted**: a red banner appears, and 30 seconds later lawmen ride in on common horses from well out of sight and hunt you with six-shooters (a faster horse can outrun them). Get home to your base (or your faction camp if you have no base) and a 10-minute timer starts; when it ends you're in the clear. Never going home clears it after 25 minutes, and dying clears it straight away. Lawmen won't shoot you inside your base unless you shoot them from there. Take them down and more arrive a minute later. |
| **Saving** | Your faction, resources, dynamite, base (spot and tier) and horse are saved, and loaded again next time you join. Collectors come back as free collectors to place again. Returning players skip the faction menu. Nitro and wanted status aren't saved. |
| **More weapons** | Open the **Weapons** menu (button on the left) to craft your faction's weapons with all three resources. Warriors: tomahawk, spear, rifle. Settlers: axe, rifle. Outlaws: shotgun, rifle. The rifle needs a tier 2 base, and upgrading to tier 2 gives your faction's signature weapon (tomahawk, axe or shotgun) free. Tomahawks and spears can be thrown with their own button: **Q** on a keyboard, the **Throw** button on a phone, or **B** on a controller. You see it fly, and it comes back to your hand after a couple of seconds. Crafted weapons are saved. |
| **Loot bags** | When anyone goes down, a bag drops where they fell with 20% of their resources and all their crafted weapons (starter weapons never drop). Anyone can hold **E** to pick it up and use the weapons, whatever their faction. Bags vanish after 2 minutes. |
| **Bots** | Each faction is topped up with bots until it has 10 (real players + bots), up to 30 bots per server. They're named **Deputy** (Settlers) or **Drifter** (Warriors and Outlaws) and marked "(bot)". They wander their own area, shoot enemies who come close, rush to defend their faction's collectors, and some head out to fight the train guards when the Nitro Express runs. They're a bit weaker than players, drop a small bag of their faction's resource, and never drop weapons. When a real player joins a faction, one of its bots walks off and vanishes out of sight. Each bot wears one of its faction's outfits: Outlaws as leather-clad outlaws, long-coated dusters or desperados; Warriors with war bonnets, feathered headbands, roach crests or as buckskin hunters; Settlers as cowboys, farmers, prospectors or homesteaders (admin `outfits <faction>` lines them all up). |
| **Supply wagons** | Covered supply wagons (blue box, canvas bonnet, red spoked wheels, pulled by a draft horse that walks and follows the ground) come in from off the map on **two trails**: one from the east edge through the desert, and one from the west edge across the prairie and over the river on a bridge. Each drives to the Trading Post, stops for a while to sell its wares, then drives back out the way it came (each trail sends one every 90 seconds, up to 2 at a time). Every wagon carries a random load of **10 to 20 gunpowder and 5 to 10 metal**. Each has a **guard riding shotgun** who only fights back if you attack the wagon or him. **Trading:** Settlers and Warriors can press **T** next to a wagon to open a trade window and buy gunpowder and metal. Settlers pay **gold** (1 gold per gunpowder, 2 gold per metal); Warriors pay **hide** (3 hide per gunpowder, 5 hide per metal). The wagon **stops while you trade** and carries on where it was going once you press Done, walk away, or go quiet for a minute. What you pay goes into the wagon's load. **Raiding:** Warriors and Outlaws can hold **E** on a moving wagon to raid it for a random 2 to 4 gunpowder and 1 to 2 metal (3 to 6 in all, or whatever is left); that comes out of its load and makes the guard come after you. **Settlers can't raid wagons or shoot the guard.** A Warrior who raids or attacks a wagon **they traded with** becomes **wanted** (only that wagon counts). **Kill the guard** and he drops some gunpowder, and the wagon **breaks down**: the horse bolts, the wagon slumps and stops, and anyone can hold **E** to loot everything left in it, including the gold and hide traders paid in. A broken wagon disappears after 3 minutes. No raiding or looting inside town. |
| **Powder depots** | Five small depots scattered around no-man's-land give 1 gunpowder per grab. |
| **Bandit camps** | Three camps in no-man's-land, each with 3 bandits who stroll around their campfire. Get close and they shoot, close in and circle you for a better angle, but they give up once you're about 90 studs from their camp (and they're slower than you on foot). Each bandit drops a small bag of a random resource. A cleared camp fills up again after 2 minutes. |
| **Ghost town** | An abandoned town and mine in the far north-east corner of no-man's-land, haunted by 4 tough ghost outlaws. Clear them, then hold **E** on the strongbox at the mine entrance for 8 of each resource, with a 15% chance of the rare **Ghost Lantern** (a glowing lantern on your hip, saved forever). The ghosts and strongbox come back after 2 minutes. |
| **Bounty board** | Walk up to the board in the Trading Post and hold **E** to see jobs: hunt a wanted player, escort a supply wagon, or clear a bandit camp. One job at a time; each pays a mix of resources. |
| **Weekly events** | Each week features one event: **Gold Rush** (gold counts double and rich gold rocks pop up in no-man's-land), **Stampede** (buffalo herds charge across no-man's-land; they trample you but give lots of meat and hides) or **Dust Storm** (thick dust, you can barely see). During its week the event runs every 20 minutes for 5 minutes. In Studio the first one starts a minute after Play; set `Config.Events.ForceEvent` (for example to `"Stampede"`) to choose which. |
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
  animals, gold rocks, powder kegs, lumber, an axe, trees to chop, fallen trees, wild mustangs, quarter horses and appaloosas, `hurthorse` to test horse health, loot bags), **Travel** (every
  town and landmark, other players, Ctrl+click teleport), **Me** (fly, mouse lock, hide cursor, noclip, god
  mode, heal, speed, switch faction) and **World** (start the train, a supply wagon
  on the east or west trail, break down the nearest wagon, trade with, refill or check the nearest wagon, forget your wagon trades, or an event now, refill camps, regrow chopped trees, refill fallen trees, fast lumber, day/night).
- **Command bar:** type a command and press Enter; Up/Down repeats old ones.
  `help` lists them all. A few examples:
  `give all 500`, `give game 50` (meat and hide), `give metal 20`, `wagon east`, `wagon west`, `wagonbreak` (kills the guard on the nearest wagon so you can loot it), `tp brokenwagon`, `wagontrade` (jumps you to the nearest wagon and opens its trade window; Settlers or Warriors), `wagonfill` (refills the nearest wagon), `wagoninfo` (its load and who has traded with it), `wagonforget` (raiding wagons you traded with is no crime again), `give dynamite 10`, `kegs 2`, `wildhorse appaloosa`,
  `pickaxe`, `pickaxe off`, `goldpiece 3`, `give lumber 20`, `weapon axe`, `tree` (a pine to chop; `tree cottonwood 3`), `fallentree 2`, `regrowtrees`, `refilllogs`, `fastlumber` (chopping and gathering take 3 seconds), `tp fallentree`, `tp forest`, `refillgold`, `refillrocks`, `railcheck` (checks the whole railway for ground over the track and takes you to the first bad spot), `mine`, `mine fill`, `mine release`, `tp northdiggings`, `testclaim`, `claimtier 3`, `tp rivergold`, `tp pickaxeshop`, `weapon rifle`, `weapon tomahawk`, `dummy 3`, `rangedummies`, `horse mustang`,
  `bot outlaws 5`, `bandit 4`, `animal buffalo 3`, `charge` (the nearest buffalo charges you), `animals` (how many deer and buffalo are in each area), `tp buffalohills`, `tp ghosttown`, `tp camp2`,
  `tp <player>`, `bring <player>`, `fly 150`, `speed 3`, `god`, `event stampede`,
  `train`, `clear` (removes everything you spawned), `map` (open the map),
  `tpmap <x> <z>` (teleport to a spot on the ground), `inv` (open the inventory), `cursorhide` (turn cursor hiding off and on).
- **Map teleport:** as an admin, open the map (Travel tab, `map`, or **M**) and
  click anywhere on it to teleport there.
- **Flying:** WASD (or the thumbstick) moves where the camera looks, Space goes up,
  Shift goes down.
- **Map landmarks:** the Travel tab also has each biome (Forest, Prairie North and
  South, Sagebrush Flats, Badlands, Painted Desert, Mountains), Devil's Tower and
  the other buttes and mesas (you land on top), Sweetwater Lake, the River Mouth,
  the Mountain Pass and the rail bridge. `tp devilstower` works too.
- **New spots:** each faction's spawn area (`tp warriors`), the four wild horse
  ranges (`tp horsescommon`, `tp horsesmustang`, `tp horsesquarterhorse`, `tp horsesappaloosa`), Buffalo
  Hills and every buffalo herd (`tp buffaloherd1`, `tp buffalohillsherd`, `tp prairiebuffalo`, `tp sagebrushbuffalo`), the gold vein, the station, every bandit camp and powder depot,
  and the start of each wagon trail (`tp wagontraileast`, `tp wagontrailwest`).
  `tp wagon` takes you to the newest supply wagon on the road, `tp brokenwagon` to a broken-down one. `tp train` drops you into the
  nitro car beside the safe, and `trainladder` (or `trainladder back`, or the **Train ladder**
  button on the World tab) puts you beside the engine's (or caboose's) ladder to test climbing aboard.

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
   require(game.ServerScriptService.Server.MapBuilder).Rebuild()
   ```
   Studio freezes for a few seconds while it builds (the Output window says
   when it's done). It clears any old map and terrain first.
4. The whole map appears in the **Workspace > Map** folder. Press **Ctrl+S**
   (Cmd+S on Mac) to save it into your place file.

From then on the game uses your saved map exactly as you leave it. You can move,
recolour, delete or add parts, and drop in models from the Toolbox. Some things
to know:
- The railway, gold rocks, powder kegs, wagons, deer, buffalo and wild horses
  still only appear when the game starts, because the scripts spawn them.
- The game decides where each faction's spawn area is from `Center` and
  `AreaRadius` in `Config.Factions`, and where the hills, rocks and river are from
  `src/shared/Landscape.luau`, not from the parts or terrain. Decorating is
  fine, but if you move a whole faction area or a hill, ask for those to be
  changed to match.
- When the map layout changes in a future update, `Config.Map.LayoutVersion`
  goes up. A saved map from an older layout is then thrown away and rebuilt
  when you press Play (the Output window says so), so you never get stuck on an
  old map. Run the Command Bar line again to see the new one in edit mode. If
  you've decorated your map and want to keep it anyway, select **Workspace >
  Map** and tick **KeepCustomMap** in its Attributes.
- If the Command Bar builds an old version of the map after you pulled new
  code, close and reopen the place, then run the line again.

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

For a quick overview for new work, see [`docs/HANDOFF.md`](docs/HANDOFF.md).

```
default.project.json   Tells Rojo where each folder goes in Studio
src/shared/            ReplicatedStorage.Shared   (used by server and client)
  Config.luau            all tunable numbers
  Landscape.luau         biomes, spawn areas, hills, buttes, the river, railway (map shape)
  Zones.luau             which area a position is in
  Rules.luau             faction population balancing
  WeaponLooks.luau       weapon shapes, grips and which attack move each uses
  WeaponSounds.luau      gunshot, arrow, throw, bolt, pump and reload sounds
src/server/            ServerScriptService.Server
  Main.server.luau       starts everything, handles joining and respawning
  MapBuilder.luau        builds the placeholder map
  FactionService.luau    teams and the faction choice
  ResourceService.luau   gold rocks, river gold pieces, powder kegs, deer and buffalo
  GearService.luau       the pickaxe and its shop counter
  LumberService.luau     chopping trees (stumps, regrowing) and fallen trees for lumber
  Progress.luau          tells a player's screen to show the progress bar
  MineService.luau       gold mines at the diggings (buy, collect, jump claims)
  BaseService.luau       placing and upgrading bases, land claims
  CombatService.luau     melee, gun and thrown-weapon hits
  TradeService.luau      player-to-player trading
  CollectorService.luau  collectors, toll booths, dynamite, wreckage and repair
  HorseService.luau      wild horses, taming, the horse trader, riding, stealing, horse health
  NpcOutfits.luau        faction outfits for bots (hats, bandanas, headdresses, overalls)
  FilteredPrompt.luau    prompts that only certain players see
  TrainService.luau      the railway, the Nitro Express, its guards and safe
  NitroService.luau      carrying nitroglycerin, blowing up, crafting dynamite
  LawService.luau        wanted level and lawmen
  SaveService.luau       saving and loading player progress
  LootService.luau       loot bags dropped when players go down
  ItemService.luau       storing items off the hotbar and dropping them
  BotService.luau        faction bots
  WagonService.luau      supply wagons on the east and west trails, their loads, trading, guards and breakdowns
  BanditService.luau     bandit camps
  NpcGun.luau            shooting for bandits
  GhostTownService.luau  the ghost town, its ghost gang and strongbox
  CosmeticService.luau   cosmetic items (Ghost Lantern)
  BountyService.luau     bounty board jobs
  EventService.luau      weekly events
  WeaponService.luau     builds the weapon tools, owned weapons, crafting
  Inventory.luau         Gold / Meat / Hide / Gunpowder / Lumber per player
src/client/            StarterPlayerScripts.Client
  Main.client.luau       starts the interface
  Hud.luau               area name, base button, messages
  InventoryMenu.luau     Inventory button (B): hotbar, stored items, resources, Store/Drop
  PromptUi.luau          the small action prompts
  CameraLock.luau        camera follows the mouse; menus and Alt free the cursor; hides it when unused
  MapScreen.luau         Map button (M): the drawn map with you, mates and your base
  FactionPicker.luau     the faction menu
  TradeUi.luau           trade prompts and trade window
  WagonTradeUi.luau      trade window for buying gunpowder and metal from supply wagons
  WeaponController.luau  attack and Throw buttons, sends attacks to the server
  AimController.luau     aim down the sights (right-click / L2 / Aim button)
  CombatAnimation.luau   knife/spear thrusts, chops, throws, gun recoil (in code)
  Effects.luau           tracers, hit marker, thrown weapons in flight
  PromptFilter.luau      shows each player only the prompts meant for them
  HorseControls.luau     seated pose, Dismount/Whistle button (right stack), E to dismount
  HorseAnimation.luau    horse walk/trot/gallop and the legs-astride riding pose
  GatherAnimation.luau   kneeling to pick up gold pieces, swinging the pickaxe, chopping, lifting lumber
  LumberControls.luau    the "Chop tree" prompt on the nearest tree when you own an axe
  ProgressBar.luau       the progress bar for anything over 2 seconds
  WeaponsMenu.luau       the weapon crafting menu
  BountyBoard.luau       the bounty board jobs window
```

The server does all the checking (damage, costs, trades), so a hacked
client can't give itself resources.
