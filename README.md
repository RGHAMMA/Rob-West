# Rob West

A western faction game for Roblox. Pick a side (Braves, Settlers or Outlaws),
gather your faction's resource, and trade or fight for the other two so you can
build up your base.

This is the **first playable slice**: most things are still simple placeholder
blocks so the game loop can be tested before real art goes in. The first store
models are in (see **Store models** below).

**Starting a new thread?** Read [`docs/HANDOFF.md`](docs/HANDOFF.md) first: rules,
workflow, code map, what's shipped and open ideas in one short page.

## What's in this slice

| Feature | How it works right now |
| --- | --- |
| **Map** | A big map (4500 studs across) drawn from the place owner's biome sketch. Mountains run along the north and north-east edges, a big pine forest fills the north-west, the prairie covers the west and middle on both sides of the river, a sagebrush band runs down the middle, the badlands are in the south-east and the desert in the east. The neutral Trading Post town is in the middle (no fighting there). Each faction has a spawn area inside its biome with an organic (not round) shape, marked by themed border markers about 40 studs apart that follow the area's real edge (Outlaws: crooked posts with steer skulls and red rags, and the odd "KEEP OUT" board with crossed bones; Braves: painted poles with feathers and hide shields; Settlers: fence posts with blue pennants and lanterns): **Braves** fill the north-west corner of the forest out to the north and west edges of the map, **Settlers** on the prairie south of the river (it runs right up to the bank, out to the west edge and takes in part of the small south-west forest), **Outlaws** in the badlands out to the east edge, next to the desert. The areas are the round patch round each camp plus the extra land the place owner drew in (`Extend` in `Config.Factions`); the map screen tints them in the faction colour. The ground is Roblox terrain with hills, and the map ends in high hills and mountains instead of a flat edge. Invisible walls run all the way round the edge, corners included (on both maps), and anyone who still gets past them or falls under the map is put straight back inside, a little in from the edge. There is also a second map, the **Coastal map** (see **Switching to the coastal map** below); the Classic map stays the default. |
| **Trading Post (town)** | The neutral town in the middle of the map is an old western **main street**: a 30-stud-wide dirt street running east to west with raised plank boardwalks, porch roofs on posts, and false-front wooden buildings down both sides, sized for the player (doors 5 wide and 8 tall, rooms 12 high). A welcome arch stands over each end of the street ("Trading Post, No fighting in town"). Both supply-wagon trails run straight in under the arches and the wagons stop in the middle of the street; the roads to the faction camps leave from the street's ends (Braves and Settlers from the west end, Outlaws from the east). Everything within 140 studs of the middle is a no-fighting zone. **Every building can be walked into.** North side, west to east: **Stable** (red barn with big open doors, six stalls, hay, saddles and the **horse trader's counter** just inside: buy a Common horse or Mustang there, and **sell any horse** at the hitching rail out front), a **Corral**, **Blacksmith**, **General Store** (counter with the **pickaxe** sale, shelves of goods, barrels and flour sacks), **Saloon** (two storeys: long bar with bottles and a mirror, stools, card tables, a piano, swinging doors, stairs up to a gallery with three rooms, a balcony out front; you can sit on the chairs), **Bank**, **Sheriff** (jail cell, wanted posters, the **bounty board** on the boardwalk by the door) and **Post Office**. South side: **Hotel**, **Assay Office**, **Barber**, **Auction House** (brick hall with columns, rows of benches, a stage with the auctioneer's lectern, a lots board; auctions aren't running yet), **Gunsmith**, **Doctor**, **Undertaker**, **Trading Co.** and a **Church** with a bell tower. The shops other than the big four are placeholders: a counter, a few things that say what they'll be and an "Opening soon" sign. Every building has a marked spot behind its counter where a **trader NPC** will stand later. A water tower and troughs dress the street. The layout is in [`src/shared/Town.luau`](src/shared/Town.luau). |
| **Biomes and landmarks** | The area name pops up for 7 seconds whenever you walk into a new area, then fades. The **Sweetwater River** starts at **Sweetwater Lake** below the mountains (a big lobed lake with a plank jetty on its south-east shore, ready for fishing later) as a narrow stream and widens as it runs south-west past Settler Valley, ending five times as wide at the **River Mouth** on the west edge. Landmarks: **Devil's Tower**, the **Twin Buttes**, **Broken Mesa**, **Table Mesa**, **Sentinel Rock**, **Lookout Butte**, **Red Spires**, **Buffalo Hills**, the **Sand Hills** and the **Mountain Pass** where the railway comes in. The railway crosses the river on a trestle, roads cross on bridges, and there are three footbridges; otherwise you swim. Groves, boulder piles, barns and rock spires break up the long sight lines. All the shapes are in [`src/shared/Landscape.luau`](src/shared/Landscape.luau). |
| **Inventory and map** | Press **Inventory** on the right (or **B**) to see your hotbar and your inventory, with damage and range, and how much Gold, Meat, Hide, Gunpowder, Metal, Lumber, dynamite and nitro you have. **Hold** takes a weapon out, **Store** moves it off the hotbar into your inventory, **To hotbar** moves it back, and **Drop** leaves it in a loot bag anyone can pick up (starter weapons can be stored but not dropped). Resources drop 5 at a time. Press **Map** (or **M**) for the map of the frontier, with an arrow for you, dots for your faction mates and a star for your base. Inventory, Map and the base button are stacked on the right; **Place** only shows inside your faction's area. |
| **Camera and mouse** | On PC the camera follows the mouse and the cursor sits in the middle as your aim. The cursor comes back on its own when a menu is open; press **Alt** to free it (e.g. to click a button on the side) and **Alt** again to lock it. The cursor hides when it isn't in use: locked in the middle it's always hidden, even when you take out a weapon or tool (the sight dot shows while aiming), and a freed cursor hides after 3 seconds without moving and comes back when you move the mouse. Phones and gamepads work as before. Action prompts ("Hold E...") are small see-through pills. When one spot has several (a property sign's Collect, Stock up and Upgrade, a wagon's Raid and Trade, the horse trader's two breeds) they stack in a neat column instead of on top of each other. |
| **Picking a faction** | A menu appears when you join. A faction that already has 2 more players than the smallest one is greyed out. The smallest faction gets +25% gathering. |
| **Gold** (Settlers) | **Gold rocks:** you need a **pickaxe**. Settlers start with one; everyone else buys one for 10 Gold at the counter inside the General Store. Press **E** on a rock and your character pulls out the pickaxe and keeps striking it. Each strike (every 1.2 seconds) gives 1 gold, and a rock holds 100 gold, so a full rock takes 2 minutes (rich rocks on the gold vein give 2 per strike, so 1 minute). Walk away or put the pickaxe away to stop. A mined-out rock fills up again an hour later. Gold rocks sit along the south bank of the river in the south-west, a few in Settler Valley, the rich vein, and 8 fixed rocks the place owner placed: five up in and by the Granite Mountains and three on the river bank (`Config.Gathering.GoldRockSpots`, `tp goldspot1` to `tp goldspot8`). **Gold pieces:** small glinting pieces at 100 spots along the whole river, about 60% on the riverbed and 40% on the muddy strip right at the water's edge (never out in the grass). Press **E** once and you kneel and pick it up: you're held in place for 3 seconds while you bend down, and you only get the gold (1) if you stay put the whole time. Pressing a move or jump key cancels it and you don't get the piece (it stays there). Each spot gets a new piece 5 minutes later. **Mines:** see below (mines dig pay dirt, which a dirt processor turns into gold). |
| **Gunpowder** (Outlaws) | Hold **E** on a pile of powder kegs (iron-hooped barrels with a red powder band and an "XXX POWDER" plate, stacked on a pallet) to take 5 gunpowder. That empties the pile: it vanishes, and 3 minutes later a new pile turns up somewhere else. Most kegs are in the badlands. You can also raid the supply wagons (see below). |
| **Metal** (Outlaw secondary) | Only comes from the supply wagons: raid a moving wagon (1 to 2 metal a raid), buy it from a wagon (Settlers and Braves), or loot a broken-down one. It shows in your inventory and can be traded. It's spent on game traps and dirt processors. |
| **Meat and Hide** (Braves) | Deer live mostly in the forest, with some on the prairie and sagebrush flats. Big shaggy buffalo graze in herds mostly around Buffalo Hills, with a few smaller herds out on the prairie and sagebrush flats. Both walk, trot and stand on the real ground. They bolt when anyone who isn't a Brave comes near (deer at about 90 studs, buffalo at 50; Braves can walk right up). Animals with no player within 400 studs stand still to save the server work, and wake up as soon as someone comes closer, and every animal runs when it's hit, even by a Brave. Deer run faster than a player on foot but slower than any horse; buffalo run a little slower than a player on foot. A shot buffalo has a 50% chance to turn and charge whoever hit it: each hit takes over a quarter of your health, so 4 hits kill you from full. It gives up after 10 seconds, and you can outrun it. Shoot or stab them: a deer drops 1 Meat and 1 Hide, a buffalo 2 Meat and 2 Hide. (Old saves turn Game into half Meat and half Hide, rounded up. Every old Game cost is now split the same way.) |
| **Lumber** | Every tree can be chopped (the place owner's pines in the forest, the oaks and spruces on the prairie, and any placed by hand in Workspace > ChoppableTrees) if you own an **axe** (Settlers craft it, and get one free at base tier 2; anyone can loot one). Walk up to a tree and press **E**: your character pulls out the axe and swings at the trunk while wood chips fly, for **35 seconds**. Walk away or put the axe away to stop. The "Chop tree" prompt disappears as soon as the tree starts to fall. The tree tips over, lies there a few seconds and goes, leaving a stump; it grows back **5 minutes** later. 1 lumber per tree. Most trees are in the pine forest; the prairie has lone oaks and little stands of spruce. You can walk under the branches: only the trunk blocks you. **Fallen trees:** a few dead logs (about 10 on the whole map) lie in the desert and the sagebrush flats. No axe needed: press **E** and you bend down and lift the wood for **1 minute** (1 lumber). The log is used up and a new one turns up somewhere else 6 minutes later, so they get you started but you can't live off them. Lumber is saved like the other resources. |
| **Progress bar** | Anything that takes longer than 2 seconds shows a bar in the lower middle of the screen with what you're doing and the seconds left: chopping, gathering lumber, picking up gold pieces, mining a gold rock, and hold-to-use prompts such as cracking the train safe, taming or stealing a horse, opening the strongbox or jumping a mine claim. |
| **Rich nodes** | No-man's-land has a gold vein on the prairie south of the river (rich rocks, double gold per strike), rich game trails by the two buffalo herds, and powder depots in the badlands and desert. |
| **Base** | Press **Place Tent** (Settlers), **Place Brush shelter** (Braves) or **Place Bedroll camp** (Outlaws) while standing in your own area. You respawn there from then on. Bases go from **tier 1 to tier 8** (`Config.Bases.Tiers`); press **Upgrade to tier N** on the right. Each upgrade costs about twice the last and needs resources from every faction (tier 2: 10 Gold, 10 Gunpowder, 5 Meat, 5 Hide; tier 8: 2,500 Gold, 2,500 Gunpowder, 1,000 Meat, 1,000 Hide, 350 Lumber, 200 Metal). Names per faction, e.g. Settlers: Tent, Lean-to and campfire, Sod house, Log cabin, Homestead farmhouse, Frame house and barn, Ranch house, Cattle baron's estate. The camp grows with the tier: a dwelling from tier 3, a supply box from 4, a barn or second lodge from 6 (Settlers also stack hay bales by it), the place owner's fence round the camp at 7 (lightwood picket for Settlers, stick fence for Braves, darkwood for Outlaws) and a faction banner at 8. **Perks:** the cooking fire heals 4/s from tier 2 (6/s at 4, 8/s at 7); your horse comes back in 30 s from tier 3; wanted clears 5 minutes after getting home from tier 5; the dirt processor runs twice as fast from tier 6; one more toll booth, trap and mine from tier 7. **Unlocks:** toll booths need tier 3, mines tier 4, toll houses tier 5, mine shafts tier 6 (game traps are open to everyone). **Tier 8 capstones:** Braves get a **corral** (tame up to 3 extra horses, swap at the corral), Settlers a **second dirt processor** (two sacks at a time), Outlaws a **hideout** (wanted ends the moment you get home). **Stash:** press **E** at the strongbox or chest to open it. It holds 10 of each resource and 1 weapon at tier 1, up to 5,000 and 5 weapons at tier 8. Stashed things aren't dropped when you go down. **Upkeep** (tier 4 up): the supply box eats meat and lumber every day (5 and 5 at tier 4, up to 40 and 20 at tier 8), also while you're offline, and holds 7 days. Stock it up with **G**. If it runs dry, perks from tier 3 up pause and the stash locks, but you never lose a tier. **Land claim:** your base stakes out a **hexagon** of flagged stakes (68 studs from the middle to each corner; all claims are lined up the same way) that nobody else's claim can overlap; white pegs mark your build area (also a hexagon). Hold **E** at the claim sign to buy a bigger one: Quarter section (tier 4, 250 Gold, 40 Lumber), Half section (tier 6, 800 Gold, 120 Lumber, 20 Metal), Ranch (tier 8, 2,000 Gold, 250 Lumber, 50 Metal). Claims are 1.5 times the old size: 68, 90, 120 and 158 studs to the corners. **Braves' teepees:** each upgrade swaps the teepee for a bigger one, behind the camp with its door to the front: small at tiers 2-3, medium at 4-5, open at 6-7 and the big lodge at 8. All are big enough to walk into. |
| **Raiding bases** | Other factions can hold **F** at a base to plant dynamite. Tiers 1 and 2 bust open with 1 stick, 3 and 4 with 2, then 3, 4, 5 and 6 for tiers 5 to 8. Every blast makes the bomber **wanted**; damage that isn't finished within 5 minutes wears off. A busted base is never destroyed. Anyone from another faction can then hold **E** to **loot** it, with no wanted level: with the owner online one busting gives up 10% of each stashed resource and one random stashed weapon. With the owner **offline**, each looting visit takes 3% of the stash as it was when they logged off, at most 5 visits, 15% in all and 1 weapon while they're away (reset when they log back in). The base closes once its loot is taken, and can't be dynamited again until the owner repairs it (**F** at the base: 5 Lumber per tier, at most 20, plus 5 Metal from tier 5 up, paid when you start). Repairing takes **30 seconds** of work; if you have to step away (say, to fight the raiders off), it picks up where you left off. You can repair any time, so an owner who catches raiders in the act can shut them out. While it's busted and still has loot in it, the stash is jammed. When you log off, your base stays standing on that server until it closes or you join another server; loot taken from it then comes straight out of your save. Servers are self-contained: a new server starts blank. |
| **Combat** | Everyone gets a knife plus a bow (Braves) or a **Single Action** revolver (Settlers, Outlaws; it replaced the six-shooter and has a short wait between shots while the hammer is thumbed back). The knife is a Bowie knife with a walnut grip, brass guard and pommel, and a steel blade with a bright edge. Click or tap to attack: the knife and spear thrust, the tomahawk and axe chop, guns kick with recoil, and the bow shoots arrows you can see fly. Hold **right-click** (L2 on a controller, the **Aim** button on a phone) to aim down the sights with a gun or bow: with a gun you look down its iron sights, with the bow it sits just right of centre, and your shots are tighter. Guns reload by themselves when empty (six-shooter after 6 shots, rifle after 5, shotgun after 4) or early with **R**; the rifle bolt and shotgun pump are worked between shots. Each weapon has its own sound (`src/shared/WeaponSounds.luau` lists the sound IDs if you want to swap one). The six-shooter and rifle lose damage gradually with distance: the six-shooter has full damage to 70 studs, drops off until 120 and keeps that lowest damage out to its 160-stud range, the rifle full damage to 180 and drops off until its 450-stud range; the shotgun and bow don't. No friendly fire. Defenders take 15% less damage at home. Braves hit harder in melee. Killing someone drops their loot bag (see below). |
| **New guns (Blender)** | Six guns modelled in Blender from the place owner's references (`assets/guns`): the **Single Action** (the base gun), the **LeMat Revolver** (five balls of shot per pull in a tight spread, nine shots, drops off a little sooner than the Single Action), the **Dragoon** (a heavy revolver that hits about twice as hard but fires slowly), the **Winchester** (lever-action repeater, eight rounds pushed in through the side gate; the lever, bolt and hammer move when you fire and reload) and two snipers, the **Sharps** (falling-block, lever drops the breech) and the **Rolling Block** (hammer back, block rolls open), which hit very hard at long range and reload after every shot. Every one has working iron sights (aiming looks down the model's own front blade and rear notch); the snipers have a mount spot ready for a scope later. Each gun has three **skins**: Standard (the craftable one), **Nickel & Ivory** (tier 2) and **Gilded** (tier 3, gold scroll engraving); tiers 2 and 3 will be bought in game later, and for now the admin command `gunskin` puts them on. Numbers are in `Config.Weapons`; which skin image goes with which tier is `Config.Assets.GunSkins`. Craft the new guns from the Weapons menu (LeMat and Dragoon: Settlers and Outlaws, base tier 3; Winchester: everyone, tier 3; Sharps: Braves and Settlers, tier 4; Rolling Block: Braves and Outlaws, tier 4). |
| **Trading** | Walk up to another player and press **T** (or tap **Trade**). Both sides set what they give; when both press **Ready** a 7-second countdown starts, and either player can press **Cancel** or **Not ready** to stop it before it goes through. Changing an offer un-readies both players. |
| **Properties (toll booths, game traps, mines)** | Three kinds of property you buy at a sign on the map, all working the same way: they **make goods on a timer** and hold up to a limit (collect at the sign with **E**); some **eat meat and gunpowder every day** from their own supplies (stock them up with **G**; when any supply runs out they stop); some **break down** every few days and stop until you **repair** them (**F**); traps **spring** and stop until you **reset** them (**F**, free). Tier 2 is an **upgrade** of the one you own (**U**). The sign shows what's stored, the supplies and how long until the next repair or reset. Properties are **saved** and keep working while you're offline: when you come back they're back on their spot (or the nearest free one) with everything they made and ate while you were gone (up to their limits, 30 days at most). Your counts show on the right of the screen. |
| **Toll booths** (Outlaws, up to 2, needs a tier 3 base; toll house needs tier 5) | 4 sites for sale beside the East wagon trail (the Outlaw side; the West trail has none). **Tier 1, toll booth:** 200 Gold, 50 Meat, 100 Gunpowder, 25 Lumber. A small covered booth with a keeper inside and a gate arm over the trail. Makes 2 gunpowder and 1 metal an hour and 1 gold every 2 hours (holds 100 gunpowder, 50 metal, 25 gold). Eats 25 meat and 25 gunpowder a day; holds 100 gunpowder and 50 meat of supplies and comes with them full. Repair every 5 days: 5 Gold, 2 Lumber. **Tier 2, toll house** (upgrade: 500 Gold, 100 Meat, 200 Gunpowder, 50 Lumber): bigger booth with a porch, powder kegs, crates, lantern and flag, two gate arms. Makes 5 gunpowder, 2 metal and 1 gold an hour (holds 250 gunpowder, 150 metal, 50 gold). Same upkeep; holds 250 gunpowder and 150 meat, tops up to 200 gunpowder and 100 meat when upgraded. Same repairs. |
| **Game traps** (anyone, up to 3) | On the game trails (antler posts in the Braves' Lands, rich ones by the buffalo herds). **Tier 1, snare trap:** 50 Gold, 20 Hide, 10 Metal, 10 Lumber. A bent sapling with a noose over the trail. Catches 1 rabbit every 30 minutes, up to 10. Reset every 5 hours. Repair every 3 days: 5 Hide, 2 Lumber. **Tier 2, lean-to trap** (upgrade: 50 Gold, 30 Hide, 30 Metal, 20 Lumber): poles and brush leaning on a ridge pole over a deadfall. 2 rabbits every 30 minutes, up to 48. Reset every 24 hours. Repair every 5 days: 5 Hide, 5 Lumber. Caught rabbits lie beside the trap. **Collecting:** you kneel and work each rabbit with a knife for 15 seconds; each gives 1 Meat and 1 Hide. Walk away to stop; what's left stays in the trap. |
| **Mines** (anyone, up to 2, needs a tier 4 base; mine shaft needs tier 6) | Two patches of hill country near Settler Valley hold the **diggings**: the **North Diggings** just across the river from the Settler camp (6 plots) and the **South-East Diggings** (4 plots). Two lone plots are hidden in the Granite Mountains, each at the head of a narrow ravine and out of sight of each other: **Eagle Rock Mine** (north of Sweetwater Lake) and **Lost Cabin Mine** (west of the pass). Hold **E** on a plot's sign to buy. **Tier 1, mining pit:** 500 Gold, 20 Lumber, 50 Meat, 200 Gunpowder. A pit with timber cribbing, a windlass and bucket, a ladder and full sacks, worked by a hired **miner** (slouch hat, beard, red flannel, suspenders, pickaxe on his shoulder). Digs 1 sack of **pay dirt** every 30 minutes, up to 12. No upkeep. Repair every 5 days: 10 Gold, 5 Lumber. **Tier 2, mine shaft** (upgrade: 1,500 Gold, 50 Lumber, 100 Meat, 400 Gunpowder): a timbered tunnel into the hill with a minecart full of ore on rails; the miner gets a leather lamp helmet, canvas work coat, gloves, knee pads and a tool belt. Digs 2 sacks every 30 minutes, up to 30. Eats 25 meat and 25 gunpowder a day; holds 125 meat and 400 gunpowder and comes with 100 meat and 400 gunpowder, a grace period after upgrading. Repair every 7 days: 20 Gold, 5 Lumber. Waiting sacks pile up by the sign. Anyone from another faction can hold **F** for 8 seconds to **jump your claim** and take it over with the pay dirt in it. Bases can't be placed over the diggings. |
| **Pay dirt and the dirt processor** | Pay dirt is a resource you carry (and can trade). Once your base is tier 2, a staked-out spot appears beside it: hold **E** to build a **dirt processor** (150 Gold, 30 Lumber, 10 Metal), a sluice with a hopper, water barrel and gold pan. Hold **E** at it to run your pay dirt through: 5 seconds a sack, 10 Gold each. Walk away to stop. It's saved with your base. |
| **Dynamite** | If you carry dynamite, hold **F** at the sign of another faction's toll booth or game trap to plant it. After 4 seconds it blows up: it's wrecked, you take half of what it stored, and anyone within about 14 studs gets hurt (you too, so run!). Settler-owned ones need 2 sticks. Anyone except the owner can wreck traps on the rich game trails in no-man's-land. The owner **repairs** a wreck for its normal repair cost. (Dynamite can't be earned yet. It will come from the Nitro Express train.) |
| **Horses** | Four breeds, slowest and commonest first: **Common horse** (1.5x walking speed), **Mustang** (2x), **Quarter Horse** (2.5x) and the rare **Appaloosa** (3x). Commons roam the whole prairie, mustangs only north of the river, quarter horses along the river and lake banks, and appaloosas only the prairie near the mountains. Hold **E** to tame one (Braves are faster and almost always succeed). The **horse trader** at the counter inside the town's **Stable** sells common horses and mustangs (the horse waits for you in the stable aisle); the rarer breeds are wild-only. Ride or whistle your horse to the **hitching rail in front of the stable** and hold **E** to **sell it** for gold only: 5 for a Common, 12 for a Mustang, 18 for a Quarter Horse and 25 for an Appaloosa (`Config.Horses.SellPrices`). Hold **E** on your horse to ride: you sit astride it and it walks, trots and gallops with your speed. You can shoot and stab while riding. The **Dismount** / **Whistle for horse** button sits at the top of the right-hand button stack. On a keyboard, press **E** to get off; if an E prompt is showing while you ride (like "Climb aboard" on the train), E does that instead. Hold **F** on someone else's unattended horse to steal it (Outlaws are faster). Horses have big health pools (wild 250 to 600, tamed 400 to 1000, by breed), show their health when hurt, and owned horses heal slowly when left alone. Anyone can shoot wild horses; owned horses can be shot by other factions and come back at your base after a minute. |
| **Nitro Express** | Every hour (every 3 minutes in Studio, first one 45 seconds after you press Play) a train comes in through the mountain pass in the north, runs down the west side of the river, loops across it, stops by the station south of town and heads east into the desert. The track runs on a raised gravel embankment (3 studs, with sloped sides you can walk up) and crosses the river on a trestle. The countdown is the small pill at the top centre, next to the weekly event timer. The train has seven cars: the engine, the tender, a flatcar, the armoured **nitro car in the middle**, another flatcar, a boxcar and a caboose. Four guards are spread along it (on the tender, both flatcars and the caboose's back platform) and shoot anyone close. The engine cab and the caboose have **ladders on both sides**: run or ride alongside and press **E** ("Climb aboard") to climb on, straight off your horse if you're riding. Take the guards out, then hold **E** on the safe in the nitro car to grab a vial of nitroglycerin (3 per train). Carrying nitro slows you down; if you get shot or land a hard fall, it blows up. Knife a carrier down to take their vials. Use the **Craft dynamite** button to turn 1 nitro + 5 gunpowder into 2 dynamite. |
| **Wanted and lawmen** | Blowing up a toll booth or trap, robbing the Nitro Express (cracking its safe) or stealing a horse makes you **wanted**: a red banner appears, and 30 seconds later lawmen ride in on common horses from well out of sight and hunt you with six-shooters (a faster horse can outrun them). Get home to your base (or your faction camp if you have no base) and a 10-minute timer starts (5 minutes with a tier 5+ base; Outlaws with a tier 8 hideout are cleared on the spot); when it ends you're in the clear. Never going home clears it after 25 minutes, and dying clears it straight away. Lawmen won't shoot you inside your base unless you shoot them from there. Take them down and more arrive a minute later. |
| **Saving** | Your faction, resources, dynamite, base (spot, tier, land claim, stash, supply box and whether it's busted), horse and corral are saved, and loaded again next time you join. Toll booths, traps and mines are saved with what's in them and catch up on what they made while you were away; so is your dirt processor. Returning players skip the faction menu. Nitro and wanted status aren't saved. |
| **More weapons** | Open the **Weapons** menu (button on the left) to craft your faction's weapons with all three resources. Braves: tomahawk, spear, rifle. Settlers: axe, rifle. Outlaws: shotgun, double-barrel, rifle (Settlers can make the double-barrel too). The **double-barrel** fires two big blasts (7 pellets each, a quick second barrel) and then breaks open to reload two shells; it needs a tier 2 base. The rifle needs a tier 2 base, and upgrading to tier 2 gives your faction's signature weapon (tomahawk, axe or shotgun) free. Tomahawks and spears can be thrown with their own button: **Q** on a keyboard, the **Throw** button on a phone, or **B** on a controller. You see it fly, and it comes back to your hand after a couple of seconds. Crafted weapons are saved. |
| **Loot bags** | When anyone goes down, a bag drops where they fell with 20% of their resources and all their crafted weapons (starter weapons never drop). Anyone can hold **E** to pick it up and use the weapons, whatever their faction. Bags vanish after 2 minutes. |
| **Bots** | Each faction is topped up with bots until it has 10 (real players + bots), up to 30 bots per server. They're named **Deputy** (Settlers) or **Drifter** (Braves and Outlaws) and marked "(bot)". They wander their own area, shoot enemies who come close, rush to defend their faction's toll booths and traps, and some head out to fight the train guards when the Nitro Express runs. They're a bit weaker than players, drop a small bag of their faction's resource, and never drop weapons. When a real player joins a faction, one of its bots walks off and vanishes out of sight. Each bot wears one of its faction's outfits: Outlaws as leather-clad outlaws, long-coated dusters or desperados; Braves with war bonnets, feathered headbands, roach crests or as buckskin hunters; Settlers as cowboys, farmers, prospectors or homesteaders (admin `outfits <faction>` lines them all up). |
| **Supply wagons** | Covered supply wagons (blue box, canvas bonnet, red spoked wheels, pulled by a draft horse that walks and follows the ground) come in from off the map on **two trails**: one from the east edge through the desert, and one from the west edge across the prairie and over the river on a bridge. Each drives to the Trading Post, stops for a while to sell its wares, then drives back out the way it came (each trail sends one every 90 seconds, up to 2 at a time). Every wagon carries a random load of **10 to 20 gunpowder and 5 to 10 metal**. Each has a **guard riding shotgun** who only fights back if you attack the wagon or him. **Trading:** Settlers and Braves can press **T** next to a wagon to open a trade window and buy gunpowder and metal. Settlers pay **gold** (1 gold per gunpowder, 2 gold per metal); Braves pay **hide** (3 hide per gunpowder, 5 hide per metal). The wagon **stops while you trade** and carries on where it was going once you press Done, walk away, or go quiet for a minute. What you pay goes into the wagon's load. **Raiding:** Braves and Outlaws can hold **E** on a moving wagon to raid it for a random 2 to 4 gunpowder and 1 to 2 metal (3 to 6 in all, or whatever is left); that comes out of its load and makes the guard come after you. **Settlers can't raid wagons or shoot the guard.** A Brave who raids or attacks a wagon **they traded with** becomes **wanted** (only that wagon counts). **Kill the guard** and he drops some gunpowder, and the wagon **breaks down**: the horse bolts, the wagon slumps and stops, and anyone can hold **E** to loot everything left in it, including the gold and hide traders paid in. A broken wagon disappears after 3 minutes. No raiding or looting inside town. |
| **Powder depots** | Five small depots scattered around no-man's-land give 1 gunpowder per grab. |
| **Bandit camps** | Four camps in no-man's-land (the north prairie under the mountains, the sagebrush south of Devil's Tower, the Painted Desert and the southern badlands), each with 3 bandits who stroll around their campfire. Get close and they shoot, close in and circle you for a better angle, but they give up once you're about 90 studs from their camp (and they're slower than you on foot). Each bandit drops a small bag of a random resource. A cleared camp fills up again after 2 minutes. |
| **Ghost town** | An abandoned town and mine in the far north-east corner of no-man's-land, haunted by 4 tough ghost outlaws. Clear them, then hold **E** on the strongbox at the mine entrance for 8 of each resource, with a 15% chance of the rare **Ghost Lantern** (a glowing lantern on your hip, saved forever). The ghosts and strongbox come back after 2 minutes. |
| **Bounty board** | Walk up to the board on the boardwalk outside the Sheriff's office in the Trading Post and hold **E** to see jobs: hunt a wanted player, escort a supply wagon, or clear a bandit camp. One job at a time; each pays a mix of resources. |
| **Weekly events** | Each week features one event: **Gold Rush** (gold counts double and rich gold rocks pop up in no-man's-land), **Stampede** (buffalo herds charge across no-man's-land; they trample you but give lots of meat and hides) or **Dust Storm** (thick dust, you can barely see). During its week the event runs every 20 minutes for 5 minutes. In Studio the first one starts a minute after Play; set `Config.Events.ForceEvent` (for example to `"Stampede"`) to choose which. |
| **Store models** | The place owner's models from the Creator Store replace the placeholder blocks. One copy of each lives in **ReplicatedStorage > Assets** (the game moves them there by itself the first time it runs or the map is rebuilt, removing any scripts inside); the game copies them wherever they're needed, and falls back to the old blocks if one is missing. A backup of all of them is in [`assets/RobWestAssets.rbxm`](assets/RobWestAssets.rbxm). How each one sits (turn, size, sink into the ground) is in `Config.Assets.Models`. **Scenery:** the map no longer has generated trees, rocks, grass tufts, sagebrush or block cacti. Instead: a real **pine forest** of the place owner's grey and red pines (all 11 kinds, about 3,000 trees, with a few clearings) with **trails** the Braves have cut out from their camp (bare dirt, no trees), **prairie oaks** and little stands of **spruce** on the prairie, one **big wheat field** on the prairie west of the river bridge, the **desert cactus**, **spike cactus** and the **three-cactus group** in the desert and badlands, the **desert rock** now and then in the desert and badlands (and a few at twice the size), **tumbleweeds** in the desert, badlands and sagebrush flats (and the odd one on the prairie), and little **wheat** patches on the sagebrush flats and prairie (`Config.Assets.Scenery` sets how often each turns up per biome). **Town:** hitching posts along the street in front of the shops (and at the saloon and stable), and stacks of crates by the blacksmith, the water tower and both ends of the street. **Camps:** the campfire model at every base and bandit camp. **Animals:** the new **deer** (not rigged yet, so it glides) and the new rigged **buffalo** (its legs, neck and tail walk, trot and gallop). **Horses:** the rigged store horse is used for every breed for now, legs, neck and tail animated. **Braves' bases:** one teepee at a time, swapped for a bigger one as the base grows (see Base). **Braves' camp:** six of the medium teepees round the spawn camp, doors towards the fire. The tree models the place owner keeps in Workspace > ChoppableTrees are moved into the Assets folder the same way. **Map refresh:** when the scenery changes, `Config.Map.SceneryVersion` goes up and a kept map (KeepCustomMap) swaps its scenery, town and faction decorations by itself; the admin console's **Refresh scenery** does the same on demand. **Items:** the dynamite bundle (fuse burning) when dynamite is planted, and the new pickaxe. **Gun skins:** revolver (six-shooter), repeater (rifle), shotgun and the new double-barrel. Each sits with its barrel on the gun's sight line (`SightLine` in `Config.Assets.Models`), so it's in the hand and lines up when aiming. The rifle has **iron sights** (front post, notched rear sight); aiming puts the tip of the front post right on the crosshair. |
| **Server** | StreamingEnabled is on. |

Not in this slice yet (planned next): NPC traders, and building inside your land claim.

All the numbers (damage, costs, how many nodes, etc.) are in
[`src/shared/Config.luau`](src/shared/Config.luau), so they're easy to tweak.

## Admin console (for testing)

A cheat console for testing. It only works in Roblox Studio. In a live game
it's switched off unless you set `Config.Admin.AllowInLiveGames = true`, and
then only the place's owner and the user IDs in `Config.Admin.UserIds` get it.
Every command is checked on the server.

- **Open it:** press **`** (the key left of 1) or click **Admin** at the top left.
- **Buttons:** four tabs. **Spawn** (resources, dynamite, nitro, every weapon one
  by one, gun skins tier 1 to 3 for every Blender gun, target dummies to practise on, horses, bots, bandits, ghosts, lawmen,
  animals, gold rocks, powder kegs, toll booths, traps and mines at either tier, base tier 2, a dirt processor, pay dirt, lumber, an axe, trees to chop, fallen trees, store models (desert cactus, desert rock and a big one, wheat, tumbleweed, each teepee, grey pine, red pine, prairie oak, spruce, and a list of which ones the place has), base tier 6, wild mustangs, quarter horses and appaloosas, `hurthorse` to test horse health, loot bags), **Travel** (every
  town building, landmark, other players, Ctrl+click teleport), **Me** (fly, mouse lock, hide cursor, noclip, god
  mode, heal, speed, movement check, unroot, switch faction) and **World** (start the train, a supply wagon
  on the east or west trail, break down the nearest wagon, trade with, refill or check the nearest wagon, forget your wagon trades, or an event now, list your properties, fast-forward them 1 hour, 5 hours or a day, fill their storage or supplies, empty supplies, make them need a repair, spring traps, wreck, fix or upgrade them, refill camps, regrow chopped trees, refill fallen trees, fast lumber, rebuild the town, show the trader spots, day/night).
- **Command bar:** type a command and press Enter; Up/Down repeats old ones.
  `help` lists them all. A few examples:
  `weapon winchester`, `weapon sharps`, `weapon rollingblock`, `weapon lemat`, `weapon dragoon`, `gunskin winchester 3` (swap a Blender gun's skin: 1 Standard, 2 Nickel & Ivory, 3 Gilded; `gunskin all 2` for every one), `give all 500`, `give game 50` (meat and hide), `give metal 20`, `wagon east`, `wagon west`, `wagonbreak` (kills the guard on the nearest wagon so you can loot it), `tp brokenwagon`, `wagontrade` (jumps you to the nearest wagon and opens its trade window; Settlers or Braves), `wagonfill` (refills the nearest wagon), `wagoninfo` (its load and who has traded with it), `wagonforget` (raiding wagons you traded with is no crime again), `give dynamite 10`, `kegs 2`, `wildhorse appaloosa`,
  `pickaxe`, `pickaxe off`, `goldpiece 3`, `give lumber 20`, `weapon axe`, `tree` (one of the place owner's trees to chop; `tree oak 3`, `tree redpine`, `tree spruce` pick by part of the name), `rescenery` (swaps the scenery, town and faction decorations for the latest without rebuilding the ground), `horizon` / `horizon off` (rebuilds or removes the backdrop past the coastal map's edges), `asset list` (which store models are in ReplicatedStorage > Assets), `asset desertcactus 3` (place store models in front of you; `asset desertrock 1 2` is twice the size: any of PicketFence, DarkFence, StickFence, HayWagon, HayBale, Cactuses, Campfire, Crates, DesertCactus, HitchingPost, DesertRock, Deer, DoubleBarrelShotgun, Dynamite, LargeTeepee, Revolver, OpenTeepee, Shotgun, SpikeCactus, SmallTeepee, Teepee, WinchesterRepeater, Buffalo, Horse, Repeater, Tumbleweed, Pickaxe, Wheat), `weapon doublebarrel`,, `fallentree 2`, `regrowtrees`, `refilllogs`, `fastlumber` (chopping and gathering take 3 seconds), `tp fallentree`, `tp forest`, `refillgold`, `refillrocks`, `railcheck` (checks the whole railway for ground over the track and takes you to the first bad spot), `tollbooth 1` / `tollbooth 2`, `trap 1` / `trap 2`, `mine 1` / `mine 2` (a free one, that tier, on the nearest free site), `prop list`, `prop ff 5` (fast-forward production, upkeep and wear 5 hours; add `toll`, `trap` or `mine` for just one kind), `prop fill`, `prop stock`, `prop empty`, `prop break`, `prop spring`, `prop wreck`, `prop fix`, `prop upgrade`, `prop release`, `prop tp mine`, `basetier 2` (any tier 1 to 8), `base` (status), `stash` (fill your stash), `supplies 0` / `supplies 7` (empty or fill the supply box), `basebust`, `baseloot`, `baseoffline on` / `baseoffline off` (offline raid rules), `give dynamite 5`, `processor`, `give paydirt 10`, `tp tollsiteeast`, `tp gametrail`, `tp mytollbooth`, `tp mytrap`, `tp mymine`, `tp myprocessor`, `tp northdiggings`, `testclaim`, `claimtier 3`, `tp rivergold`, `tp pickaxeshop`, `weapon rifle`, `weapon tomahawk`, `dummy 3`, `rangedummies`, `horse mustang`,
  `bot outlaws 5`, `bandit 4`, `animal buffalo 3`, `charge` (the nearest buffalo charges you), `animals` (how many deer and buffalo are in each area, and how many are asleep because nobody is near), `tp buffalohills`, `tp ghosttown`, `tp camp2`,
  `tp <player>`, `bring <player>`, `fly 150` (the console closes so WASD, Space and Shift fly you; press ` to open it again), `speed 3`, `god`, `event stampede`,
  `train`, `clear` (removes everything you spawned), `map` (open the map),
  `tpmap <x> <z>` (teleport to a spot on the ground),
  `tp saloon`, `tp generalstore`, `tp auctionhouse`, `tp stable`, `tp sellhorse` (by the stable's hitching rail), `tp hotel` (every building in town has one, by its name with no spaces), `town` (rebuilds the town from the latest layout without rebuilding the whole map), `traderspots` (shows where trader NPCs will stand), `inv` (open the inventory), `cursorhide` (turn cursor hiding off and on), `movement` (your walk speed and jump, and anything holding you in place or slowing you), `unroot` (clears all of that if you ever get stuck).
- **Which map:** `mapinfo` (or **Which map?** on the World tab) says whether
  you're on the Classic or Coastal map and how to switch. On the coastal map the
  wagon buttons are **East** and **North** (`wagon north`, `tp wagontrailnorth`),
  and the Travel tab adds the coast: `tp portlanding`, `tp settlerharbor`,
  `tp smugglerscove`, `tp turtleisland`, `tp smokeisland`, `tp lanternrock`,
  `tp wreckreef`, `tp wheatsea`, `tp hillcountry`, `tp estuaryswamp`,
  `tp northerndiggings`, `tp estuarydiggings`, `tp hiddenmine` and the rest.
- **Map teleport:** as an admin, open the map (Travel tab, `map`, or **M**) and
  click anywhere on it to teleport there.
- **Flying:** WASD (or the thumbstick) moves where the camera looks, Space goes up,
  Shift goes down.
- **Map landmarks:** the Travel tab also has each biome (Forest, Prairie North and
  South, Sagebrush Flats, Badlands, Painted Desert, Mountains), Devil's Tower and
  the other buttes and mesas (you land on top), Sweetwater Lake, the River Mouth,
  the Mountain Pass and the rail bridge. `tp devilstower` works too.
- **New spots:** each faction's spawn area (`tp braves`), the four wild horse
  ranges (`tp horsescommon`, `tp horsesmustang`, `tp horsesquarterhorse`, `tp horsesappaloosa`), Buffalo
  Hills and every buffalo herd (`tp buffaloherd1`, `tp buffalohillsherd`, `tp prairiebuffalo`, `tp sagebrushbuffalo`), the gold vein, the station, every bandit camp (`tp camp1` to `tp camp4`) and powder depot, the two lone mountain mines (`tp eaglerockmine`, `tp lostcabinmine`), the 8 fixed gold rocks (`tp goldspot1`...),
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

### Switching to the coastal map
There are two maps: the **Classic** map (the default, everything above) and the
**Coastal** map built from the place owner's draft 3 coastal picture. Same game, same
factions, same loops; only the land is different. To switch:

1. Save a copy of your place first (**File > Save to File As...**), so you can
   always go back.
2. In the **Explorer**, click **Workspace**. In the **Properties** window, scroll
   down to **Attributes**, click **+**, name it `MapLayout`, pick **string** and
   type `Coastal` as the value. (Delete it, or type `Classic`, to go back.)
3. Press **Ctrl+S**, then close the place and open it again (Studio remembers
   the old scripts until you do).
4. Run the Command Bar line from the section above:
   ```
   require(game.ServerScriptService.Server.MapBuilder).Rebuild()
   ```
   The coastal map is bigger (5,040 by 5,760 studs), so this takes a minute or
   two. The Output window says "Built the Coastal map" when it's done.
   Press **Ctrl+S**.
5. Press Play. In the admin console, `mapinfo` (or **Which map?** on the World
   tab) says which map you're on.

What's on the coastal map:
- **Sea** along the west and south, with beaches, a sandstone coast in the
  south-east, two inlets (Cedar Inlet, the Braves' cove in the north-west, and Smuggler's Cove), and
  islands: **Gull Island**, **Driftwood Key**, **Skull Rock**, **Turtle Island**,
  **Lantern Rock** (with a lighthouse), **Smoke Island** (an old volcano with a
  crater), the **Twin Sisters** and **Wreck Reef** with a shipwreck. You can swim
  out; boats aren't in yet.
- **Wharves:** **Port Landing** south of town (a no-fighting zone like the
  Trading Post), **Settler Harbor**, **Smuggler's Cove** in the Outlaw south (a bay
  ringed by rock outcrops, reached by a narrow channel from the sea or a slot
  through the rocks on foot),
  and a small **canoe landing** in Cedar Inlet.
- **Factions:** Braves in the **Cedar Woods** in the north-west, Settlers in
  **Settler Valley** along the south-west coast, Outlaws in the badlands in the
  south-east.
- **New biomes:** **Hill Country** round the Northern Diggings, the **Wheat Sea**
  across the river below Sweetwater Lake (tall wheat, with a buffalo herd), the **Estuary
  Swamp** and **Cedar Marsh** (mud and pools), spruce stands and beaches.
- **Water:** the Sweetwater River runs from the lake south-west to an estuary on
  the south coast, with **Cedar Creek**, **Coyote Creek**, **Falls Creek** and
  **Snowmelt Run** feeding it (they wind). Roads and the railway cross on bridges.
  Cedar Creek starts in Cedar Inlet, the Braves' cove, so once boats are in you
  can paddle from the sea up the creek through the Braves' woods to the river.
- **North wagon trail:** runs right beside the railway, down through the
  mountain pass (wide enough for both) and over the river by the rail bridge.
- **Mines:** the **Northern Diggings** (6 plots) and **Estuary Diggings** (4
  plots, on the prairie east of the river where it meets the badlands and the
  swamp), plus two lone mines, **Lost Cabin Mine** and the **Hidden Mine**.
  There is no Eagle Rock Mine on this map.
- **Past the edges:** the world doesn't just stop at the edge walls. The sea
  runs on to the horizon off the west and south coasts, a forest stretches away
  beyond the northern mountains (and on past the Cedar Woods in the north-west
  corner), and the desert carries on past the east edge, red beside the
  badlands. Where two meet they're blended: the forest ends in a rocky headland
  into the sea, the desert in dunes and a sandy beach, a mountain ridge splits
  forest from desert in the north-east and a few mesas split the desert from the
  badlands. It's all cheap stand-ins (flat ground and sea, rounded tree crowns,
  dunes, mesas, about 900 parts with no collision or shadows) that every player
  gets when they join. `horizon` rebuilds it and `horizon off` takes it away to
  compare (also **Rebuild horizon** / **Horizon off** on the World tab). The
  numbers are in `Config.Map.Horizon`.
- **Hills and valleys:** the coastal land isn't flat any more. It climbs from
  the sea (a few studs up at the beaches, cliffs where forest, mountains or
  badlands meet the sea) to the mountains, about 40 studs higher in the north.
  Each biome has its own shape: low foothills under the mountains, forest
  ridges with ravines, big rolling swells in the **Wheat Sea**, gentle rolls on
  the prairie, dry washes in the sagebrush, a dune sea in the desert, and the
  **Red Rock Plateau** (about 50 studs up) in the badlands, cut by gulches and
  **Coyote Canyon**. The river and creeks cut valleys down to the water, with
  **Sweetwater Bluffs** and a terrace above the river below the lake; Settler
  Valley and the estuary stay low. The railway and roads climb gently (rail no
  steeper than 2.5 in 100, roads 8 in 100) with cuttings and embankments, and
  every camp, mine, depot, herd and town sits on a flat pad at its own height.
  Steep slopes turn to rock. Ground textures: grass with blades on the prairie
  and in the woods, golden-brown leafy grass under the **Wheat Sea** (which
  spans the river below Sweetwater Lake, with a strip of prairie between it and
  the lake; the wheat grows right over the buffalo's grazing ground and the
  stampede path). The **Sagebrush Flats** are a band from the badlands up to the
  mountains east of the lake, between the prairie (which now runs from the
  river past town) and the desert. **Rope bridges** (8) hang across narrow gulches on the
  Red Rock Plateau (`tp ropebridge1` to `tp ropebridge8`; spans and sag in
  `C.RopeBridges` in `CoastalShapes.luau`). New Travel places: `tp sweetwaterbluffs`,
  `tp coyotecanyon`, `tp redrockplateau`. All the numbers are in `C.Relief` in
  `CoastalShapes.luau`.
- **Fences, hay wagon and hay bales** (both maps): the place owner's models (`fence 3-post
  lightwood picket`, `fence 5-post darkwood`, `stick fence`, `wagon with hay
  bales`) are picked up from Workspace (or a folder in it) into
  ReplicatedStorage > Assets the next time the map is built or `rescenery` runs,
  as PicketFence, DarkFence, StickFence and HayWagon. One bale is copied out of
  the wagon as **HayBale** (the biggest piece named "hay" or "bale"; to pick
  another, put a single bale named `Hay Bale` in Workspace before that). They
  turn up at farmsteads on the prairie and in the Wheat Sea (barn, darkwood
  paddock, hay wagon, bales), as hay in the wheat, round the Settlers' barns and
  in picket runs on their land, as a stick-fence horse pen by the Braves' camp,
  beside the Outlaws' shacks, in the town's hay piles and round tier 7 bases.
  Numbers in `Config.Assets.Farm`; code in `src/server/Props.luau`.
- **Wagon trails:** one from the east edge and one from the **north** edge down
  past the lake (the classic west trail isn't on this map).
- Everything else (train, gold, kegs, depots, bandit camps, ghost town, herds,
  horses, events) is placed for the new land.

Good to know:
- A base you saved on one map can't be used on the other: when you join a
  different map than the one you left it on, it asks you to place it again
  (your tier, stash and everything else are kept).
- Trees you placed by hand in **Workspace > ChoppableTrees** stay where they
  are when you switch, so check them after building.
- Each map keeps its own `LayoutVersion`, so switching maps always rebuilds.

### Turning on saving in Studio
Saving uses Roblox DataStores, which Studio blocks until you allow it:
1. Publish the place once (**File > Publish to Roblox**) if you haven't yet.
2. On the **Home** tab click **Game Settings**, then **Security**.
3. Turn on **Enable Studio Access to API Services** and click **Save**.

Without this the game still runs; it just doesn't save, and the Output window says so.

### Testing trading or fighting with two players
In Studio, open the **Test** tab, set the player count to **2** next to
**Clients and Servers**, and click **Start**. Two game windows open. Pick
different factions and walk them up to each other.

When you press Play in Studio you start with 60 of each resource and 3 dynamite,
so you can try upgrades and trading straight away. In a real server everyone starts at 0.
(Change this in `Config.StudioStartingResources`.)

### Setting the server size to 45
Server size isn't stored in the code. After you publish the place, go to the
Creator Dashboard, open the experience, then **Places > (your place) > Configure
place** (or **Server fill** settings) and set **Server size** to 45.

## How the code is laid out

For a quick overview for new work, see [`docs/HANDOFF.md`](docs/HANDOFF.md).

```
default.project.json   Tells Rojo where each folder goes in Studio
assets/RobWestAssets.rbxm  backup of the place owner's store models (not synced by Rojo; drag into ReplicatedStorage if the place loses its Assets folder)
src/shared/            ReplicatedStorage.Shared   (used by server and client)
  Config.luau            all tunable numbers
  Landscape.luau         biomes, spawn areas, hills, buttes, the river, railway (map shape)
  CoastalShapes.luau     the coastal map's shapes (coast, sea, islands, creeks, biomes); Landscape uses it when MapLayout = Coastal
  Relief.luau            coastal hills and valleys (heights per biome, valleys cut down to water, biome shapes)
  Town.luau              the Trading Post's layout: main street, every building, named spots (counters, trader spots)
  Zones.luau             which area a position is in
  Rules.luau             faction population balancing
  WeaponLooks.luau       weapon shapes, grips and which attack move each uses (and the store-model gun skins)
  GunModels.luau         measurements of the Blender guns (sights, moving parts), made by assets/guns/source
  Assets.luau            the place owner's store models in ReplicatedStorage > Assets: finding, copying, sizing and welding them
  WeaponSounds.luau      gunshot, arrow, throw, bolt, pump and reload sounds
src/server/            ServerScriptService.Server
  Main.server.luau       starts everything, handles joining and respawning
  Props.luau             the place owner's fences, hay wagon and hay bales (fence runs and rings, bale stacks)
  MapBuilder.luau        builds the map (terrain, faction areas, town, scenery from the store models)
  HorizonBuilder.luau    the backdrop past the coastal map's edges (endless sea, forest, desert)
  TownBuilder.luau       builds the Trading Post: street, boardwalks, buildings with walls, doors, windows and furniture
  FactionService.luau    teams and the faction choice
  ResourceService.luau   gold rocks, river gold pieces, powder kegs, deer and buffalo
  GearService.luau       the pickaxe and its counter in the General Store
  LumberService.luau     chopping trees (stumps, regrowing) and fallen trees for lumber
  Progress.luau          tells a player's screen to show the progress bar
  PropertyService.luau   toll booths, game traps and mines: sites, buying, upgrades, production, upkeep, repairs, dynamite, claim jumping, saving
  PropertyModels.luau    their looks, the toll keeper and miner, trapped rabbits, pay dirt sacks, the dirt processor
  DirtProcessorService.luau  the dirt processor add-on at tier 2 bases (pay dirt into gold)
  LongAction.luau        the one place that says what a player is busy doing (mining, gold pickup, chopping, rabbits, pay dirt): pose, progress bar, timed stand-still actions
  Movement.luau          the only place that sets players' walk speed and jump (roots, speed caps like nitro, horse speed)
  BaseService.luau       bases: placing, tiers 1-8 and their perks, stash, upkeep, raiding, land claims
  BaseModels.luau        what a base looks like at each tier
  CombatService.luau     melee, gun and thrown-weapon hits
  TradeService.luau      player-to-player trading
  HorseService.luau      wild horses, taming, the stable's horse trader (buy and sell), riding, stealing, horse health
  NpcOutfits.luau        faction outfits for bots (hats, bandanas, headdresses, overalls), the miner (two tiers) and toll keeper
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
  StashUi.luau           the base stash window (E at your strongbox or chest)
  InventoryMenu.luau     Inventory button (B): hotbar, stored items, resources, Store/Drop
  PromptUi.luau          the small action prompts
  CameraLock.luau        camera follows the mouse; menus and Alt free the cursor; hides it when unused
  RootedInput.luau       tells the server when you press a move or jump key while held in place (cancels a gold pickup)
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
  GatherAnimation.luau   kneeling to pick up gold pieces, swinging the pickaxe, chopping, lifting lumber, kneeling to process rabbits with a knife
  LumberControls.luau    the "Chop tree" prompt on the nearest tree when you own an axe
  ProgressBar.luau       the progress bar for anything over 2 seconds
  WeaponsMenu.luau       the weapon crafting menu
  BountyBoard.luau       the bounty board jobs window
```

The server does all the checking (damage, costs, trades), so a hacked
client can't give itself resources.
