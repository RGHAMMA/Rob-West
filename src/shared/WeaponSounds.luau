--[[
	WeaponSounds: the sound each weapon makes. Every player's screen plays
	these at the character who fired, so you hear other people's shots from
	where they are (louder sounds carry further).

	All of these are free public sound effects from the Roblox Creator Store
	(mostly the ProSoundEffects library). To swap one, find a sound in Studio's
	Toolbox (Audio), copy its ID, and paste it below as "rbxassetid://<ID>".

	Volume: 0 to 10 (1 = normal).  Speed: playback speed, which also changes
	the pitch (below 1 = deeper and heavier).  Range: studs until it's silent.
]]

export type SoundSpec = { Id: string, Volume: number, Speed: number?, Range: number? }

local WeaponSounds = {}

local REVOLVER = "rbxassetid://9119298682" -- Smith Wesson 38 Revolver 2 (SFX)
local SHOTGUN = "rbxassetid://9112910543" -- 12 Gauge Shotgun 3 (SFX)
local RIFLE = "rbxassetid://9114727327" -- Gun Single Shots 15 (SFX)
local SWISH_WOOD = "rbxassetid://9126284289" -- Wood Swish Ruler Whoosh Fast Movement In Air (SFX)
local SWISH_BASEBALL = "rbxassetid://9113318154" -- Baseball Swish 2 (SFX)
local SWISH_SWORD = "rbxassetid://9119749822" -- Sword Swishes 1 (SFX)
local REVOLVER_RELOAD = "rbxassetid://2041035308" -- Revolver Reload
local BOLT = "rbxassetid://3719415248" -- Hunting Rifle Bolt Back
local PUMP = "rbxassetid://254833653" -- Shotgun Pump
local SHELL = "rbxassetid://9113633463" -- Bullet Shell Eject 1 (SFX)

-- Firing. Shotgun is the loudest boom, then the rifle, then the six-shooter.
WeaponSounds.Fire = {
	SixShooter = { Id = REVOLVER, Volume = 1.2, Speed = 1, Range = 350 },
	Rifle = { Id = RIFLE, Volume = 1.8, Speed = 0.85, Range = 550 },
	Shotgun = { Id = SHOTGUN, Volume = 2.5, Speed = 0.95, Range = 650 },
	Bow = { Id = SWISH_WOOD, Volume = 1.1, Speed = 1.35, Range = 120 }, -- string snap and arrow whoosh
} :: { [string]: SoundSpec }

-- Throwing (played as the weapon leaves the hand)
WeaponSounds.Throw = {
	Tomahawk = { Id = SWISH_BASEBALL, Volume = 1.2, Speed = 0.85, Range = 120 }, -- spinning whirr
	Spear = { Id = SWISH_WOOD, Volume = 1.3, Speed = 0.8, Range = 120 }, -- long heavy whoosh
} :: { [string]: SoundSpec }

-- Melee swings
WeaponSounds.Swing = {
	Knife = { Id = SWISH_SWORD, Volume = 0.7, Speed = 1.3, Range = 60 },
	Spear = { Id = SWISH_WOOD, Volume = 0.8, Speed = 1, Range = 70 },
	Tomahawk = { Id = SWISH_BASEBALL, Volume = 0.9, Speed = 1, Range = 70 },
	Axe = { Id = SWISH_BASEBALL, Volume = 1, Speed = 0.75, Range = 70 },
} :: { [string]: SoundSpec }

-- Working the action between shots, and reloading
WeaponSounds.Bolt = { Id = BOLT, Volume = 0.9, Speed = 1, Range = 80 } :: SoundSpec
WeaponSounds.Pump = { Id = PUMP, Volume = 1.1, Speed = 1, Range = 90 } :: SoundSpec
WeaponSounds.Reload = {
	SixShooter = { Id = REVOLVER_RELOAD, Volume = 0.9, Speed = 1, Range = 70 },
	Rifle = { Id = SHELL, Volume = 0.8, Speed = 1, Range = 70 }, -- each round pushed in
	Shotgun = { Id = SHELL, Volume = 0.9, Speed = 0.85, Range = 70 }, -- each shell pushed in
} :: { [string]: SoundSpec }

return WeaponSounds
