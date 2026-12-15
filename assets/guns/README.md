# The Blender guns

Six guns built in Blender from the reference pictures (the place owner's "Assets Ref"
folder): **Single Action** (replaces the six-shooter), **LeMat**, **Dragoon**,
**Winchester**, and the two snipers, **Sharps** and **Rolling Block**.

Each folder has:

| File | What it is |
| --- | --- |
| `<Gun>.fbx` | The model for Roblox Studio, wearing its Standard (tier 1) skin. Each moving part is its own piece: `Hammer`, `Cylinder` (revolvers), `Lever` and `Bolt` (Winchester), `Lever` and `BreechBlock` (Sharps), `Breech` (Rolling Block). The game finds them by those names, so keep them. |
| `<Gun>_T1.jpg` | Standard skin (already inside the .fbx) |
| `<Gun>_T2.jpg` | Tier 2 skin, **Nickel & Ivory**: nickel plating, polished brass, rosewood, ivory grips |
| `<Gun>_T3.jpg` | Tier 3 skin, **Gilded**: black-blue steel with gold scroll engraving, gold, ebony burl, pearl grips |
| `<Gun>_preview.jpg` | All three skins side by side |
| `Winchester/Winchester_Rigged.fbx` | The Winchester with its bones and two animations, `Fire` (hammer falls, lever stroke) and `LeverReload` (four rounds through the side gate, then a lever stroke) |

The Blender files (`.blend`, with all three skins as materials `Skin_T1/T2/T3`
and, for the Winchester, the rig and animations) are on the place owner's Desktop
in "Rob West Guns". They're not kept here, to keep the repo small.

## Putting them in the game

1. In Studio, **Home > Import 3D**, pick `SingleAction.fbx`, and press **Import**
   with the normal settings. It lands in Workspace named `SingleAction`. Do the
   same for the other five (`Winchester`, `Sharps`, `RollingBlock`, `LeMat`,
   `Dragoon`). Don't rename them.
2. In the Command Bar run
   `require(game.ReplicatedStorage.Shared.Assets).Collect()`
   (it moves them into ReplicatedStorage > Assets), then press **Ctrl+S**.
3. Tier 2 and 3 skins: upload the 12 `_T2.jpg` and `_T3.jpg` pictures as
   **Images** (Creator Hub, or Studio's Asset Manager), the same way as the horse
   skins, and paste each id into `Config.Assets.GunSkins.Images` as
   `"rbxassetid://<id>"`.

Until a model is imported, its gun shows as a simple block gun and still works.
The game turns, sizes and places each model on its own, and lines its moving
parts up with their pivots, so the import settings don't matter.

## Testing

Admin console, **Spawn** tab: one button per new gun, and **Gun skins tier 1 / 2 / 3**.
Commands: `weapon winchester`, `gunskin winchester 3`, `gunskin all 2`.

## Changing them

`source/` has the Blender scripts (Blender 5.3; runs without the Blender window):

```
python build.py <out folder> [gun names]     # models, skins, previews, .fbx, .blend, gundata.json
python gen_luau.py <out>/gundata.json src/shared/GunModels.luau
```

`guns.py` has each gun's shape (in inches, side view), `skins.py` the three
skin looks, `build.py` bakes the skins and exports. After a rebuild, run
`gen_luau.py` so the game's measurements (`GunModels.luau`) match the model.
