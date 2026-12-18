# Horse skins

One image per breed for the store horse (ReplicatedStorage > Assets > Horse).
Every part of that horse uses the same side-view photo, so each skin is a
repaint of that photo's layout: same shape, new colours, halter removed.

| File | Breed | Coat |
| --- | --- | --- |
| `horse_Common.png` | Common | Dun: sandy, dark stripe down the back, faint leg bars |
| `horse_Mustang.png` | Mustang | Bay: red-brown, black legs, mane and tail, small white star |
| `horse_QuarterHorse.png` | Quarter Horse | Glossy black with a white blaze |
| `horse_Appaloosa.png` | Appaloosa | Leopard: white with dark spots, pink-grey muzzle |

## Using them in the game

1. Upload the four PNGs in Studio (View > Asset Manager > Images > Bulk Import).
2. Right-click each image > Copy Asset ID.
3. Paste each id into `Skin` for its breed in `Config.Horses.Breeds`
   (`src/shared/Config.luau`), e.g. `Skin = "rbxassetid://1234567890",`.

`HorseService` puts the breed's skin on every part of the horse when it builds
one. A breed with `Skin = ""` keeps the original photo.

## Remaking them

`source/paint.py` paints the skins from the original photo, which Studio's
Export Selection on the Horse writes as `neck_diff.png`:

    pip install numpy scipy pillow
    python3 source/paint.py path/to/neck_diff.png out

`source/preview.py` renders each skin on the exported horse in Blender
(`pip install bpy`, Blender 5.3), and `source/load.py` loads the `Export.obj`.
