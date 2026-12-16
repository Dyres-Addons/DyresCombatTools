local addonName, ns = ...
-- Off while DCT is off (Core.lua): no frames, events, or commands.
if not ns.active then
    return
end

-- Group warnings and tank tools. Dyre's Toolkit had them from 2.9.0 (Dyre,
-- 2026-11-10) to 2.15.x; they moved here with the swing timer (Dyre,
-- 2026-11-26). Threat labels on nameplates and the target (Threat.lua), the
-- Pet Taunt warning (PetTaunt.lua), secure marker and ping buttons on a bar
-- (TankButtons.lua), the pull countdown (Pull.lua), and the diagnostics
-- (TankProbe.lua). Their settings are sections of DCT's own page under
-- "Dyre's AddOns" (GroupSettings.lua). This file owns the shared table
-- `ns.tank`, the per-character settings (DyresCombatToolsCharDB), their
-- repair and their one-time copy from Dyre's Toolkit, the commands, the API
-- checks, and startup.
--
-- One owner per feature (the Toolkit's Owners.lua): DCT claims the kinds
-- "threat", "warn:petTaunt", "tank:markers", "tank:pings", "tank:pull", and
-- "tank:pullDisplay" at SELF_PRIORITY, above a class Tools AddOn's 10, so an
-- AddOn that has its own copy (Dyre's Buff Reminders' Pet Taunt warning) sees
-- DCT own it and yields. A feature runs only while DCT owns its kind. The
-- claim needs `## Group: DyresToolkit` in the TOC.
local DTT = {}
ns.tank = DTT

DTT.ADDON = addonName
DTT.SELF_PRIORITY = 50
DTT.KINDS = {threat = "threat", petTaunt = "warn:petTaunt", markers = "tank:markers", pings = "tank:pings",
    pull = "tank:pull", pullDisplay = "tank:pullDisplay"}

function DTT.Report(message)
    ns.Report(message)
end

-- Combat data can be a secret value on Forever: code may store it and pass it
-- to the client (FontString:SetFormattedText takes it), but never compare,
-- concatenate, index, or print it.
function DTT.IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
end

-- Text for diagnostics that never touches a secret value's contents.
function DTT.Describe(value)
    if DTT.IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

-- Registered only where the client says the event exists: registering an
-- unknown event is an error (Era lacks some).
function DTT.EventExists(event)
    return type(C_EventUtils) == "table" and type(C_EventUtils.IsEventValid) == "function"
        and C_EventUtils.IsEventValid(event) == true
end

-- Dyre's Toolkit, as the files reach it (Core.lua checked it).
function DTT.Toolkit()
    return ns.toolkit, "ok"
end

-- Raid markers by index, as the game numbers them for /tm.
DTT.MARKERS = {
    [1] = "Star", [2] = "Circle", [3] = "Diamond", [4] = "Triangle",
    [5] = "Moon", [6] = "Square", [7] = "Cross", [8] = "Skull",
}
-- The "next marker" order: skull first, then the kill markers. Moon is left
-- out: Warlock Tools Forever (Banish) and Mage Tools Forever (Polymorph) put
-- it on their crowd-control targets by default.
DTT.DEFAULT_MARKER_ORDER = {8, 7, 6, 4, 3, 2, 1}
DTT.PULL_MIN, DTT.PULL_MAX, DTT.DEFAULT_PULL = 1, 60, 10
-- Pull bar height, whole pixels (Dyre, 2026-12-10, after dyne221 on
-- CurseForge asked to adjust the bars' thickness). Default 6 (Dyre,
-- 2026-12-11: "3, you don't even really see them"); 3 was the old fixed height.
-- Up to 12 (Dyre, 2026-12-11: "up to I think 12px (2x default)").
DTT.BAR_HEIGHT_MIN, DTT.BAR_HEIGHT_MAX, DTT.DEFAULT_BAR_HEIGHT = 2, 12, 6
-- Saves before BAR_HEIGHT_SAVES 1 hold 3 for everyone (1.6.0 wrote the old
-- default), so a saved 3 becomes the new default once; another value stays.
DTT.OLD_BAR_HEIGHT, DTT.BAR_HEIGHT_SAVES = 3, 1
-- Threat label offsets (Dyre, 2026-11-11), whole pixels added to the place.
DTT.OFFSET_MIN, DTT.OFFSET_MAX = -50, 50
-- Threat label size, whole percent of the label's base size (Dyre,
-- 2026-11-13: "scale up or down, up to 100% (2x) it's default size"); down
-- to half.
DTT.SCALE_MIN, DTT.SCALE_MAX, DTT.DEFAULT_SCALE = 50, 200, 100
-- The nameplate label's base size is twice the old one (Dyre, 2026-11-27:
-- "The size it is now (200% bigger than the original) becomes 100%, slider
-- stays the same, just the origin moves."). The target frame label keeps its
-- base size. Threat.lua multiplies plateScale by this.
DTT.PLATE_BASE_SCALE = 2
-- Saves before SCALE_SAVES 1 hold plateScale on the old base: a choice is
-- halved once (same look), and the old default 100 stays 100 (the new,
-- bigger default look).
DTT.SCALE_SAVES = 1
-- Each label setting's own default. plateX -20 (Dyre, 2026-11-27: "-20px
-- then, it looks good where it is"); the others 0 and 100%. A saved offset
-- stays; only a missing or bad value gets these.
DTT.LABEL_DEFAULTS = {plateX = -20, plateY = 0, targetX = 0, targetY = 0, plateScale = 100, targetScale = 100}
-- Threat view (author, 2026-11-10): "auto" finds whether you tank by the
-- tank bar's rule (Threat.lua TankReasons); "tank" and "dps" force a view. "dps" is also the healer view.
DTT.THREAT_MODES = {"auto", "tank", "dps"}
-- Where the threat label sits beside a nameplate's health bar. Left by
-- default (Dyre, 2026-11-14: "default position for threat indicator should
-- be on the left of nameplates, and DIES should be on the right"), so DIES
-- keeps the right side. Until 2.9.1 the default was right; SanitizeDB always
-- saved the default, so a save from before PLACE_SAVES 1 that says "right"
-- becomes "left" once.
DTT.PLATE_PLACES = {"left", "right", "above", "below"}
DTT.PLACE_SAVES = 1
-- The widgets' default places (Dyre, 2026-12-08: "make these the defaults for
-- new players"; the places on his Priest): the swing timer under the
-- character (its top edge 185 units below the screen's center: it grows
-- from its top), the tank bar at the top of the screen (its center 29 units
-- below the top edge, 4 left of center; from the top, so it stays on screen
-- on a smaller UI). The Toolkit's widget saves a place only when the player
-- drags it, so a save from before PLACE_DEFAULTS 1 with no place gets the
-- old default written in once (the DDT 1.10.0 way): existing players do not
-- move. Reset position and the profile's Defaults give the new places.
DTT.PLACE_DEFAULTS = 1
DTT.SWING_POINT = {point = "TOP", relativePoint = "CENTER", x = 0, y = -185}
DTT.BAR_POINT = {point = "CENTER", relativePoint = "TOP", x = -4, y = -29}
DTT.OLD_SWING_POINT = {point = "CENTER", relativePoint = "CENTER", x = 0, y = -160}
DTT.OLD_BAR_POINT = {point = "CENTER", relativePoint = "CENTER", x = 0, y = -180}
-- The tank bar: "auto" shows it while you tank (Threat.lua TankBarWanted:
-- group role Tank or raid main tank, Defensive Stance, Bear Form, Righteous
-- Fury; the same rule as the threat view); "always"
-- and "never" force it. Its key bindings work with the bar hidden.
DTT.BAR_MODES = {"auto", "always", "never"}
-- Warning sounds (Dyre, 2026-11-11: "The sound for "turning red" needs to be
-- configurable."): one list for the red sound and the losing sound. Each is
-- a SOUNDKIT key where the client has it, else the number. Every key and
-- number is in SoundKitConstants.lua on both clients (Gethe/wow-ui-source
-- forever 1.60.1 70888, Mainline; classic_era 1.15.9 70576, Vanilla),
-- except 847, the quest failed sound DTT used before: no SOUNDKIT key on
-- either client, so it plays by number. These are the "Game Warnings" group.
--
-- Dyre's Sounds (Dyre, 2026-11-11: "add all the Dyre's Sounds as options"):
-- when its library is loaded (the global DyresSounds, RequireContract(1),
-- with the functions in SOUND_LIBRARY_API), every sound it lists follows as
-- its own groups, saved by its key (Resolve) and played through
-- DyresSounds.Play on the Master channel. Its files are never copied here
-- (licensing). A saved key it does not have (or the library missing or too
-- old) stays saved; the default game sound plays until it is back.
DTT.SOUND_GROUP = "Game Warnings"
DTT.SOUNDS = {
    {key = "none", label = "None"},
    {key = "raidWarning", label = "Raid warning", kit = "RAID_WARNING", id = 8959},
    {key = "questFailed", label = "Quest failed", id = 847},
    {key = "readyCheck", label = "Ready check", kit = "READY_CHECK", id = 8960},
    {key = "alarmClock", label = "Alarm clock", kit = "ALARM_CLOCK_WARNING_3", id = 12889},
    {key = "bossEmote", label = "Boss emote", kit = "RAID_BOSS_EMOTE_WARNING", id = 12197},
    {key = "bossWhisper", label = "Boss whisper", kit = "UI_RAID_BOSS_WHISPER_WARNING", id = 37666},
    {key = "queueReady", label = "Battleground ready", kit = "PVP_THROUGH_QUEUE", id = 8459},
    {key = "mapPing", label = "Map ping", kit = "MAP_PING", id = 3175},
    -- The game's battleground countdown sounds, the pull countdown's
    -- defaults (both clients' SoundKitConstants.lua).
    {key = "countdownTick", label = "Countdown tick", kit = "UI_BATTLEGROUND_COUNTDOWN_TIMER", id = 25477},
    {key = "countdownGo", label = "Countdown go", kit = "UI_BATTLEGROUND_COUNTDOWN_FINISHED", id = 25478},
}
DTT.SOUND_CHOICES, DTT.SOUND_LABELS = {}, {}
for _, sound in ipairs(DTT.SOUNDS) do
    DTT.SOUND_CHOICES[#DTT.SOUND_CHOICES + 1] = sound.key
    DTT.SOUND_LABELS[sound.key] = sound.label
end
-- The warning defaults are Dyre's Sounds 1.5.0's "Dyre's Alerts: Bell buzz"
-- and "Dyre's Alerts: Cartoon shake" (Dyre, 2026-11-11: "set these as the
-- defaults, I like them fairly well"). Without Dyre's Sounds, with one
-- before 1.5.0 (no such key), or with the key not playable, each plays its
-- game fallback (SOUND_FALLBACK, the defaults before): the raid warning for
-- red, quest failed for losing; the menu then shows that game sound.
DTT.DEFAULT_RED_SOUND, DTT.DEFAULT_LOSING_SOUND = "alertbellbuzz", "alertshake"
DTT.DEFAULT_PULL_TICK, DTT.DEFAULT_PULL_GO = "countdownTick", "countdownGo"
DTT.SOUND_FALLBACK = {alertbellbuzz = "raidWarning", alertshake = "questFailed"}
-- Saved values that were only the defaults before: SanitizeDB always wrote
-- the default, so a save cannot tell a choice from a default. Since
-- SOUND_SAVES 1, only a player's own choice is saved (nil is the default),
-- and these old defaults become nil once.
DTT.SOUND_SAVES = 1
local OLD_SOUND_DEFAULTS = {redSound = "raidWarning", losingSound = "questFailed",
    pullTick = "countdownTick", pullGo = "countdownGo"}

-- The sound to play for a game choice, or nil for "none" or another choice.
function DTT.SoundID(choice)
    for _, sound in ipairs(DTT.SOUNDS) do
        if sound.key == choice and sound.id then
            local kit = sound.kit and type(SOUNDKIT) == "table" and SOUNDKIT[sound.kit]
            return type(kit) == "number" and kit or sound.id
        end
    end
end

local function GameSound(choice)
    return DTT.SOUND_LABELS[choice] ~= nil
end

local SOUND_LIBRARY_API = {"Groups", "List", "Play", "Playable", "Resolve", "Label", "Parts"}

-- Dyre's Sounds' interface when loaded with contract 1 and every function
-- DTT uses, else nil. Read each time: it may load after the toolkit.
function DTT.SoundLibrary()
    local library = rawget(_G, "DyresSounds")
    if type(library) ~= "table" or type(library.RequireContract) ~= "function" then
        return nil
    end
    local ok, api = pcall(library.RequireContract, 1)
    if not ok or type(api) ~= "table" then
        return nil
    end
    for _, name in ipairs(SOUND_LIBRARY_API) do
        if type(api[name]) ~= "function" then
            return nil
        end
    end
    return api
end

-- A saved choice that is a Dyre's Sounds key this client can play: its own
-- key (Resolve), else nil.
function DTT.LibrarySound(choice)
    local library = DTT.SoundLibrary()
    if not library or type(choice) ~= "string" or GameSound(choice) then
        return nil
    end
    local key = library.Resolve(choice)
    if type(key) == "string" and library.Playable(key) == true then
        return key
    end
end

-- A default's game sound: itself when it is one, else its fallback.
function DTT.GameFallback(default)
    if GameSound(default) then
        return default
    end
    return DTT.SOUND_FALLBACK[default] or "none"
end

-- The default in effect: a game default, a playable Dyre's Sounds default,
-- else its game fallback.
function DTT.DefaultSound(default)
    if GameSound(default) then
        return default
    end
    return DTT.LibrarySound(default) or DTT.GameFallback(default)
end

-- The choice in effect: nil is the default; a game choice, a playable
-- Dyre's Sounds key, else the default in effect (a saved key the library
-- does not have, or no library).
function DTT.EffectiveSound(choice, default)
    if choice == nil then
        return DTT.DefaultSound(default)
    end
    if GameSound(choice) then
        return choice
    end
    return DTT.LibrarySound(choice) or DTT.DefaultSound(default)
end

function DTT.SoundLabel(choice)
    if GameSound(choice) then
        return DTT.SOUND_LABELS[choice]
    end
    local key = DTT.LibrarySound(choice)
    return key and DTT.SoundLibrary().Label(key) or nil
end

-- Plays a choice on the Master channel (heard with game sounds turned down).
-- speech: what a Dyre's Sounds text-to-speech choice says. A Dyre's Sounds
-- choice that does not play falls back to the default's game sound.
function DTT.PlayChoice(choice, default, speech)
    local effective = DTT.EffectiveSound(choice, default)
    if not GameSound(effective) then
        local played = DTT.SoundLibrary().Play(effective, speech, "Master")
        if played == true then
            return true
        end
        effective = DTT.GameFallback(default)
    end
    local id = DTT.SoundID(effective)
    if id and type(PlaySound) == "function" then
        PlaySound(id, "Master")
        return true
    end
    return false
end

-- A choice picked in the settings plays once, never in combat.
function DTT.PreviewSound(choice, default, speech)
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        return false
    end
    return DTT.PlayChoice(choice, default, speech)
end

local function OneOf(value, choices)
    for _, choice in ipairs(choices) do
        if value == choice then
            return value
        end
    end
    return choices[1]
end

local function IsWholeNumber(value)
    return type(value) == "number" and value == value and value == math.floor(value)
end

-- default: the setting's own (DTT.LABEL_DEFAULTS), else 0.
function DTT.SanitizeOffset(value, default)
    if not IsWholeNumber(value) then
        return IsWholeNumber(default) and default or 0
    end
    return math.max(DTT.OFFSET_MIN, math.min(DTT.OFFSET_MAX, value))
end

-- default: the setting's own (DTT.LABEL_DEFAULTS), else DEFAULT_SCALE.
function DTT.SanitizeScale(value, default)
    if not IsWholeNumber(value) then
        return IsWholeNumber(default) and default or DTT.DEFAULT_SCALE
    end
    return math.max(DTT.SCALE_MIN, math.min(DTT.SCALE_MAX, value))
end

function DTT.SanitizePull(value)
    if not IsWholeNumber(value) then
        return DTT.DEFAULT_PULL
    end
    return math.max(DTT.PULL_MIN, math.min(DTT.PULL_MAX, value))
end

function DTT.SanitizeBarHeight(value)
    if not IsWholeNumber(value) then
        return DTT.DEFAULT_BAR_HEIGHT
    end
    return math.max(DTT.BAR_HEIGHT_MIN, math.min(DTT.BAR_HEIGHT_MAX, value))
end

local function BarHeight(db)
    if db.barHeightSaves ~= DTT.BAR_HEIGHT_SAVES and db.pullBarHeight == DTT.OLD_BAR_HEIGHT then
        return DTT.DEFAULT_BAR_HEIGHT
    end
    return DTT.SanitizeBarHeight(db.pullBarHeight)
end

-- A marker order: whole numbers 1 to 8, each once, at least one; else the default.
function DTT.SanitizeMarkerOrder(order)
    if type(order) ~= "table" then
        return {unpack(DTT.DEFAULT_MARKER_ORDER)}
    end
    local clean, seen = {}, {}
    for _, index in ipairs(order) do
        if IsWholeNumber(index) and DTT.MARKERS[index] and not seen[index] then
            seen[index] = true
            clean[#clean + 1] = index
        end
    end
    if #clean == 0 then
        return {unpack(DTT.DEFAULT_MARKER_ORDER)}
    end
    return clean
end

-- plateScale, moved once to the new base (DTT.PLATE_BASE_SCALE).
local function PlateScale(db)
    local value = db.plateScale
    if db.scaleSaves ~= DTT.SCALE_SAVES and IsWholeNumber(value) and value ~= DTT.DEFAULT_SCALE then
        value = math.floor(value / DTT.PLATE_BASE_SCALE + 0.5)
    end
    return DTT.SanitizeScale(value, DTT.LABEL_DEFAULTS.plateScale)
end

local function Flag(value, default)
    if type(value) == "boolean" then
        return value
    end
    return default
end

-- A sound choice, nil for the default; an older boolean switch (before
-- 2.9.0's dropdowns) keeps its meaning: false is "none", true the default.
-- Any key-shaped string is kept (a Dyre's Sounds key may come back with the
-- library); other values are the default. In a save from before SOUND_SAVES,
-- the old default is the default (nil) once.
local MAX_SOUND_KEY = 64
local function SoundChoice(db, key, legacy)
    local value = db[key]
    if type(value) == "string" then
        if db.soundSaves ~= DTT.SOUND_SAVES and value == OLD_SOUND_DEFAULTS[key] then
            return nil
        end
        if #value <= MAX_SOUND_KEY and value:find("^[%w_]+$") then
            return value
        end
        return nil
    end
    if value == false or (value == nil and legacy == false) then
        return "none"
    end
    return nil
end

-- Per-character settings in DyresCombatToolsCharDB (a tank and a DPS
-- character want different views), repaired on load so a damaged or older
-- table can never break DCT. All warnings are on by default (Dyre, 2026-11-10:
-- "Warnings on by default, but a user can toggle them off"). bar is the
-- widget's own store (place and scale; Widgets.lua repairs it).
-- A save made before the new default places (DCT's markers, or what the
-- Toolkit copy brings); a new character, or the profile's Defaults, is not.
local function OldPlaces(db)
    return db.placeDefaults ~= DTT.PLACE_DEFAULTS and (db.placeSaves ~= nil or db.scaleSaves ~= nil
        or db.soundSaves ~= nil or db.bar ~= nil or db.swing ~= nil)
end

local function Place(point)
    return {point = point.point, relativePoint = point.relativePoint, x = point.x, y = point.y}
end

-- The old default place, written once into a widget's store with no place.
local function KeepOldPlaces(out)
    if type(out.bar.position) ~= "table" then
        out.bar.position = Place(DTT.OLD_BAR_POINT)
    end
    if type(out.swing.frame) == "table" and type(out.swing.frame.position) ~= "table" then
        out.swing.frame.position = Place(DTT.OLD_SWING_POINT)
    end
end

function DTT.SanitizeDB(db, classFile)
    db = type(db) == "table" and db or {}
    local out = {
        plateThreat = Flag(db.plateThreat, true),
        targetThreat = Flag(db.targetThreat, true),
        threatMode = OneOf(db.threatMode, DTT.THREAT_MODES),
        platePlace = (db.placeSaves ~= DTT.PLACE_SAVES and db.platePlace == "right") and "left"
            or OneOf(db.platePlace, DTT.PLATE_PLACES),
        placeSaves = DTT.PLACE_SAVES,
        plateX = DTT.SanitizeOffset(db.plateX, DTT.LABEL_DEFAULTS.plateX),
        plateY = DTT.SanitizeOffset(db.plateY, DTT.LABEL_DEFAULTS.plateY),
        targetX = DTT.SanitizeOffset(db.targetX, DTT.LABEL_DEFAULTS.targetX),
        targetY = DTT.SanitizeOffset(db.targetY, DTT.LABEL_DEFAULTS.targetY),
        plateScale = PlateScale(db),
        scaleSaves = DTT.SCALE_SAVES,
        targetScale = DTT.SanitizeScale(db.targetScale, DTT.LABEL_DEFAULTS.targetScale),
        -- Sound choices: nil is the default (EffectiveSound).
        redSound = SoundChoice(db, "redSound", db.sound),
        losingSound = SoundChoice(db, "losingSound"),
        soundSaves = DTT.SOUND_SAVES,
        -- Off by default (Dyre, 2026-11-12: "Most people, when solo, will
        -- not want the sound.").
        soloSounds = Flag(db.soloSounds, false),
        -- Each feature section's own Enable, on by default (Dyre, 2026-11-15:
        -- "Each of the non-core ... features of DT need an individual off/on
        -- toggle"; a Shields Up user asked how to turn the threat sounds off).
        threatSounds = Flag(db.threatSounds, true),
        groupWarnings = Flag(db.groupWarnings, true),
        tankTools = Flag(db.tankTools, true),
        pullBars = Flag(db.pullBars, true),
        pullBarHeight = BarHeight(db),
        barHeightSaves = DTT.BAR_HEIGHT_SAVES,
        petTaunt = Flag(db.petTaunt, true),
        barMode = OneOf(db.barMode, DTT.BAR_MODES),
        -- A checkbox since round 9; the old "auto" and "always" are on,
        -- "never" off.
        pullDisplay = Flag(db.pullDisplay, db.pullDisplay ~= "never"),
        pullTick = SoundChoice(db, "pullTick"),
        pullGo = SoundChoice(db, "pullGo"),
        pullTimer = type(db.pullTimer) == "table" and db.pullTimer or {},
        pull = DTT.SanitizePull(db.pull),
        markerOrder = DTT.SanitizeMarkerOrder(db.markerOrder),
        bar = type(db.bar) == "table" and db.bar or {},
        warning = type(db.warning) == "table" and db.warning or {},
        -- The swing timer's settings (Swing.lua), repaired in place there.
        swing = ns.SanitizeSwing and ns.SanitizeSwing(db.swing) or (type(db.swing) == "table" and db.swing or {}),
        -- The one-time copy from Dyre's Toolkit ran on this character (never
        -- copied with a profile).
        toolkitImported = db.toolkitImported == true,
        placeDefaults = DTT.PLACE_DEFAULTS,
    }
    if OldPlaces(db) then
        KeepOldPlaces(out)
    end
    return out
end

-- The one-time copy from Dyre's Toolkit ---------------------------------------------

-- The keys Dyre's Toolkit 2.9.0 to 2.15.x saved in DyresToolkitCharDB for
-- these features (its Tank.lua SanitizeDB), and "sound", the boolean before
-- the sound dropdowns. The markers (placeSaves, soundSaves) come too, so an
-- old save is read as the Toolkit read it.
DTT.TOOLKIT_KEYS = {"plateThreat", "targetThreat", "threatMode", "platePlace", "placeSaves", "plateX", "plateY",
    "targetX", "targetY", "plateScale", "targetScale", "redSound", "losingSound", "soundSaves", "soloSounds",
    "threatSounds", "groupWarnings", "tankTools", "pullBars", "petTaunt", "barMode", "pullDisplay", "pullTick",
    "pullGo", "pullTimer", "pull", "markerOrder", "bar", "warning", "sound", "swing"}

local function DeepCopy(value, depth)
    if type(value) ~= "table" then
        return value
    end
    depth = (depth or 0) + 1
    if depth > 20 then
        return {}
    end
    local copy = {}
    for key, item in pairs(value) do
        copy[DeepCopy(key, depth)] = DeepCopy(item, depth)
    end
    return copy
end

-- The swing timer's Show from Dyre's Toolkit. DCT shows it in combat by
-- default (Dyre, 2026-11-26); Toolkit 2.15.1 saved Off as its own default
-- (defaultsVersion 2), which is not a choice. Kept: Always and In combat, an
-- Off from 2.15.0 (no defaultsVersion; its default was In combat, so Off was
-- chosen), and an Off the player picked in the Toolkit (showChosen). Else
-- DCT's default.
local function ImportedSwing(swing)
    if type(swing) ~= "table" then
        return nil
    end
    local copy = DeepCopy(swing)
    if copy.show == "off" and copy.defaultsVersion == 2 and copy.showChosen ~= true then
        copy.show = nil
    end
    copy.defaultsVersion, copy.showChosen = nil, nil
    return copy
end

-- Once per character, at DCT's first login there: the Toolkit's settings for
-- these features, copied (deep) into DCT's own table where DCT has no value.
-- The Toolkit's table is read only. Returns the table and whether anything
-- was copied.
function DTT.ImportFromToolkit(db, source)
    db = type(db) == "table" and db or {}
    if db.toolkitImported == true then
        return db, false
    end
    db.toolkitImported = true
    if type(source) ~= "table" then
        return db, false
    end
    local copied = false
    for _, key in ipairs(DTT.TOOLKIT_KEYS) do
        if db[key] == nil and source[key] ~= nil then
            if key == "swing" then
                db.swing = ImportedSwing(source.swing)
            else
                db[key] = DeepCopy(source[key])
            end
            copied = copied or db[key] ~= nil
        end
    end
    return db, copied
end

-- Until SavedVariables load, defaults, so early calls are safe.
DTT.db = DTT.SanitizeDB(nil)

-- Whether the toolkit owns a feature's kind (another Dyre's AddOn with a
-- higher claim may own it; then the toolkit's copy stays off).
function DTT.Owns(feature)
    return ns.toolkit.IsOwner(DTT.KINDS[feature], DTT.ADDON) == true
end

-- Commands ---------------------------------------------------------------------------

local USAGE = "Use /dct (settings), /dct pull [seconds], /dct reset, /dct swing_reset, /dct debug, "
    .. "/dct debug_threat, /dct debug_taunts, /dct debug_dots, /dct debug_swing, /dct probe_arat [on|off], "
    .. "/dct probe_cast [on|off], or /dct probe_bars [on|off]."
local UNAVAILABLE = "The threat labels and tank tools are off on this client: "

-- /dct words. "" opens the settings. The swing timer's words (swing_reset,
-- debug_swing) are Swing.lua's, asked first. Dyre's Toolkit's /dyre words
-- for these (pull, tank_reset, ...) stay with the Toolkit's command.
local COMMANDS = {
    [""] = {handler = "OpenSettings"},
    options = {handler = "OpenSettings"},
    pull = {handler = "StartPull", argument = "seconds"},
    reset = {handler = "ResetBar"},
    debug = {handler = "ReportDebug", always = true},
    debug_threat = {handler = "ReportThreatProbe", always = true},
    debug_taunts = {handler = "ReportTauntProbe", always = true},
    debug_dots = {handler = "ReportDotProbe", always = true},
}
-- The command and its argument (a number for "seconds"), or nil and the
-- usage.
function DTT.ParseCommand(message)
    if type(message) ~= "string" then
        return nil, USAGE
    end
    local text = message:match("^%s*(.-)%s*$"):lower()
    local command, rest = text:match("^(%S*)%s*(.-)$")
    local entry = COMMANDS[command]
    if not entry then
        return nil, USAGE
    end
    if rest == "" then
        return command
    end
    if entry.argument ~= "seconds" then
        return nil, USAGE
    end
    local seconds = tonumber(rest)
    -- 0 cancels a running pull (as DBM's and BigWigs' /pull 0).
    if not seconds or seconds ~= math.floor(seconds) or (seconds ~= 0 and seconds < DTT.PULL_MIN)
            or seconds > DTT.PULL_MAX then
        return nil, "Give the pull time as whole seconds, " .. DTT.PULL_MIN .. " to " .. DTT.PULL_MAX
            .. ", or 0 to cancel."
    end
    return command, seconds
end

-- Runs a /dct command: the swing timer's words first (Swing.lua), then ours.
function DTT.HandleCommand(message)
    if ns.HandleSwingCommand and ns.HandleSwingCommand(message) then
        return true
    end
    -- /dct probe_bars on, off, or a toggle: pull bars solo, with your own bar
    -- (Threat.lua barProbe; session only).
    local probe = type(message) == "string" and message:match("^%s*(.-)%s*$"):lower():gsub("%s+", " ")
    if (probe == "probe_bars" or probe == "probe_bars on" or probe == "probe_bars off") and DTT.SetBarProbe then
        local on = probe == "probe_bars on" or (probe == "probe_bars" and not DTT.BarProbeOn())
        DTT.SetBarProbe(on)
        DTT.Report(on and ("probe_bars on: pull bars show solo, with your own bar last. Fight a mob, then type "
            .. "/dct debug_threat. /dct probe_bars off turns it off.") or "probe_bars off.")
        return true
    end
    local command, argument = DTT.ParseCommand(message)
    if not command then
        DTT.Report(argument)
        return true
    end
    local entry = COMMANDS[command]
    if not DTT.available and not entry.always then
        DTT.Report(UNAVAILABLE .. tostring(DTT.unavailable))
        return true
    end
    DTT[entry.handler](argument)
    return true
end

-- DCT's own page (Core.lua), never in combat.
function DTT.OpenSettings()
    ns.toolkit.OpenSettings((ns.HomeCategory()))
end

-- /dct only (Dyre, 2026-11-26: "Use /dct consistently from day one"; the
-- Toolkit's /dtt and /tanktools are not DCT's). Another AddOn can register
-- /dct too; the last one loaded wins, so DCT says so.
local SLASH_KEY = "DYRESCOMBATTOOLS"
local PRIMARY_SLASH = "/dct"
local MAX_SLASH_ALIASES = 10
SLASH_DYRESCOMBATTOOLS1 = PRIMARY_SLASH
SlashCmdList[SLASH_KEY] = function(message) DTT.HandleCommand(message) end

local function FindSlashConflict()
    for key in pairs(SlashCmdList) do
        if key ~= SLASH_KEY then
            for index = 1, MAX_SLASH_ALIASES do
                local alias = rawget(_G, "SLASH_" .. key .. index)
                if type(alias) == "string" and alias:lower() == PRIMARY_SLASH then
                    return key
                end
            end
        end
    end
end

-- Startup ----------------------------------------------------------------------------

-- Functions the other files must define: a mixed install of old and new
-- files otherwise fails silently, because the client hides Lua errors.
local REQUIRED_NAMESPACE = {"InitializeThreat", "InitializeButtons", "InitializePetTaunt", "StartPull",
    "ResetBar", "ReportThreatProbe", "ReportDebug", "ThreatRole", "InitializeGroupSettings", "ReportTauntProbe",
    "InitializeTauntProbe", "InitializeDotProbe", "ReportDotProbe"}
local REQUIRED_APIS = {
    {nil, "UnitExists"},
    {nil, "UnitThreatSituation"},
    {nil, "UnitDetailedThreatSituation"},
    {"C_Timer", "After"},
}

local function CheckInstall()
    for _, name in ipairs(REQUIRED_NAMESPACE) do
        if type(DTT[name]) ~= "function" then
            return false, "DCT's files are from different versions (missing " .. name
                .. "). Reinstall Dyre's Threat and Combat Tools, then restart the client."
        end
    end
    for _, api in ipairs(REQUIRED_APIS) do
        local owner = _G
        if api[1] then
            owner = rawget(_G, api[1])
        end
        if type(owner) ~= "table" or type(owner[api[2]]) ~= "function" then
            return false, "this client lacks " .. (api[1] and (api[1] .. "." .. api[2]) or api[2]) .. "."
        end
    end
    return true
end

local function LoadDB()
    local classFile
    if type(UnitClass) == "function" then
        classFile = select(2, UnitClass("player"))
    end
    DTT.classFile = classFile
    -- First, once per character: the Toolkit's settings for these features
    -- (the listing: "Your settings come with you"). Read only.
    local saved, copied = DTT.ImportFromToolkit(DyresCombatToolsCharDB, rawget(_G, "DyresToolkitCharDB"))
    DyresCombatToolsCharDB = DTT.SanitizeDB(saved, classFile)
    DTT.db = DyresCombatToolsCharDB
    if copied then
        DTT.Report("Copied this character's threat, tank, and swing timer settings from Dyre's Toolkit.")
    end
    -- DCT's part of the Dyre's Toolkit Profile (Toolkit 2.10.0): the settings
    -- stay per character; a copy or import writes into this same table, then
    -- DTT.ApplyProfile shows it, with no reload.
    ns.toolkit.RegisterProfilePart({
        addon = DTT.ADDON,
        title = ns.TITLE,
        current = function() return DyresCombatToolsCharDB end,
        sanitize = function(settings) return DTT.SanitizeDB(settings, classFile) end,
        characterKeys = {"toolkitImported"},
        refresh = function() DTT.ApplyProfile() end,
    })
end

-- A profile copied or imported (the Toolkit wrote it into
-- DyresCombatToolsCharDB, in place, out of combat): the widgets, threat
-- labels, tank bar, marker order, pull display, and Pet Taunt warning read it
-- again.
function DTT.ApplyProfile()
    DTT.db = DyresCombatToolsCharDB
    if ns.RefreshSwing then
        ns.RefreshSwing()
    end
    if not DTT.available then
        return
    end
    ns.toolkit.ReapplyWidgets(DTT.ADDON)
    for _, name in ipairs({"RefreshThreat", "RefreshBar", "ApplyMarkerOrder", "ApplyPullDisplay", "CheckPetTaunt"}) do
        if type(DTT[name]) == "function" then
            DTT[name]()
        end
    end
end

-- Each kind: claimed for DCT, and its feature refreshed on a change of
-- owner.
local function ClaimKinds()
    local toolkit = ns.toolkit
    for feature, kind in pairs(DTT.KINDS) do
        toolkit.ClaimOwner(kind, DTT.ADDON, DTT.SELF_PRIORITY)
        toolkit.OnOwnerChanged(kind, function()
            if DTT.OnOwnerChanged then
                DTT.OnOwnerChanged(feature)
            end
        end)
    end
end

-- From Core.lua's PLAYER_LOGIN, while DCT is active.
function ns.InitializeTank()
    LoadDB()
    -- The swing timer (Swing.lua) needs only its own APIs, not the threat API.
    if ns.InitializeSwing then
        ns.InitializeSwing()
    end
    local available, why = CheckInstall()
    DTT.available, DTT.unavailable = available, why
    local conflict = FindSlashConflict()
    if conflict then
        DTT.Report("Another AddOn (" .. conflict .. ") also uses " .. PRIMARY_SLASH
            .. "; the AddOn loaded last gets it. Options > AddOns > Dyre's AddOns > Threat and Combat Tools "
            .. "still opens the settings.")
    end
    -- Quiet at login; /dct and /dct debug say why.
    if not available then
        return
    end
    ClaimKinds()
    DTT.InitializeThreat()
    DTT.InitializePetTaunt()
    DTT.InitializeButtons()
    DTT.InitializePullDisplay()
    DTT.InitializeGroupSettings()
    ns.settingsReady = true
    DTT.InitializeTauntProbe()
    DTT.InitializeDotProbe()
end
