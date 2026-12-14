# Store models (backup)

`RobWestAssets.rbxm` holds one copy of every store model the game uses, under
the names the code looks for (see `src/shared/Assets.luau`). The live copies
live in the place file, in **ReplicatedStorage > Assets**; Rojo doesn't sync
this file.

If the place ever loses its Assets folder, drag `RobWestAssets.rbxm` into
ReplicatedStorage in Studio (or right-click ReplicatedStorage > Insert from
File) and press Ctrl+S.

To add a new model: drop it at the top of Workspace, add its name to
`Assets.Aliases` and a line to `Config.Assets.Models`, and run
`require(game.ReplicatedStorage.Shared.Assets).Collect()` in the Command Bar.
