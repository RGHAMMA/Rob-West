-- Rob West: client entry point. Starts each piece of the on-screen interface.
local Hud = require(script.Parent.Hud)
local FactionPicker = require(script.Parent.FactionPicker)
local TradeUi = require(script.Parent.TradeUi)
local WeaponController = require(script.Parent.WeaponController)
local Effects = require(script.Parent.Effects)
local CollectorPrompts = require(script.Parent.CollectorPrompts)

Hud.Start()
FactionPicker.Start()
TradeUi.Start()
WeaponController.Start()
Effects.Start()
CollectorPrompts.Start()
