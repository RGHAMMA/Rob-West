# Saddles

Seven saddles made in Blender, fitted to the store horse
(ReplicatedStorage > Assets > Horse). Each is based on one of the place
owner's reference pictures and has its own layout.

| Saddle | Rarity | Look |
| --- | --- | --- |
| `Flat` | Common | English-style: no horn, low cantle, big rounded knee flaps, thin stirrup leathers |
| `Trail` | Common | Plain working western saddle: rounded skirts, two-tone seat, short horn (everyone has it) |
| `Wade` | Uncommon | Low, wide, flat-capped horn, tall straight cantle, roughout seat and fenders, tooled skirts |
| `Roper` | Rare | Square skirts with round corners, tall wrapped horn, floral tooling, edge lacing, back cinch |
| `Vaquero` | Rare | Square skirts with silver corner plates, studded cantle, a lariat coiled on the horn |
| `BarrelRacer` | Epic | Round skirts, tall forward horn, bright lacing on every edge, brass conchos, fender badges |
| `Parade` | Legendary | Double round skirts with lacing, gold trim, studded cantle, a breast collar with conchos |

Every saddle is split into four parts by colour:

- **Main** and **Accent**: the two colours players pick (`Config.Saddles.Colors`)
- **Metal**: stirrups, conchos, rings and plates (set per saddle in `Config.Saddles.Models`)
- **Natural**: sheepskin lining, cinch and rope (`Config.Saddles.Natural`)

The game paints them, so the colours in the file don't matter.

## Putting them in the game

1. In Studio: **Home > Import 3D** (or File > Import 3D), pick `Saddles.obj`, and import it
   as one model. Leave the size at its default.
2. It arrives in Workspace as a model called **Saddles** with 29 parts:
   `Flat_Main`, `Flat_Accent` ... `Parade_Natural`, and `Fit_Torso` (a copy of the
   horse's middle that tells the game where the saddles sit; it's never shown).
3. Press Play once (or run `require(game.ReplicatedStorage.Shared.Assets).Collect()`
   in the Command Bar): the game moves **Saddles** into ReplicatedStorage > Assets
   by itself. Press **Ctrl+S**.

If a part comes in with another name, rename it back to the names above.

## Remaking them

`source/build.py` builds every saddle on the exported horse (Studio's Export
Selection on the Horse gives `Export.obj`) and writes `Saddles.blend` and
`Saddles.obj`:

    pip install bpy        # Blender 5.3 as a Python module
    HORSE_OBJ=path/to/Export.obj python3 source/build.py out

`source/preview.py` renders them on the horse:

    python3 source/preview.py out/Saddles.blend ../horse-skins/horse_Common.png previews --views=q,side

Each leather piece is laid on the horse's own body (rays cast at the horse
from outside), so the undersides follow the back and barrel; below the widest
point of the barrel the fenders hang straight down. The saddles sit where they
were built, relative to the horse's torso.
