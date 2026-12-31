local _, ns = ...
-- Off while DCT is off (Core.lua): no frames, events, or commands.
if not ns.active then
    return
end
local DTT = ns.tank

-- Swing timer and range box (Dyre's Toolkit 2.15.0; Dyre, 2026-11-24; in
-- DCT since 1.0.0, Dyre, 2026-11-26): for every class. One widget: a bar per swing (main hand, off hand, ranged) and a
-- box around them, green or red by range, with the state as text (RANGE,
-- MELEE, DEAD ZONE, TOO CLOSE, TOO FAR).
--
-- Sources, all events, no polling and no OnUpdate (checked in client on
-- Forever, 2026-11-24, Dyre's probes):
--   - PLAYER_SWING (swingDuration, swingType 0 main hand, 1 off hand, 2
--     ranged) starts a bar; the bar fills itself (StatusBar:SetTimerDuration
--     with a C_DurationUtil duration). Forever only: Classic Era has no
--     PLAYER_SWING, so there only the range box works.
--   - C_Spell.EnableSpellRangeCheck(spell, true) and SPELL_RANGE_CHECK_UPDATE
--     (spellIdentifier, isInRange, checksRange) give range. The native swing
--     range (C_SwingTimer.EnableRangeCheck, PLAYER_SWING_RANGE_UPDATE) never
--     turned on in client (checksRange false, also in combat), so it is not
--     used. The client keeps a spell's range check on across /reload, so every
--     check turned on here is turned off again when no longer wanted.
--   - Ranged: Auto Shot (Hunter), else the equipped ranged weapon's shoot
--     spell (Shoot Bow, Shoot Gun, Shoot Crossbow, Throw, wand Shoot), by
--     name. Auto Shot by ID 75 said "in range" from too far away; by name it
--     was right.
--   - Melee: one instant melee spell per class (Dyre: "Melee spell per
--     class"), each only after an in-client check: Hunter Wing Clip, all
--     ranks by name. Raptor Strike's range is true at every distance on
--     Forever (both reference AddOns say so too) and is never used.
--   - DEAD ZONE (Dyre: every ranged weapon attack has it, bow, gun,
--     crossbow, thrown, Auto Shot; wands do not): ranged out of range and
--     the target near (CheckInteractDistance index 3, about 10 yards, read
--     once at each event; true in the dead zone and in melee, false out of
--     range, also in combat).
--   - Before a class has a melee check (a Hunter below level 12, Dyre: "Yes,
--     use that"): TOO CLOSE covers the dead zone and melee together, and
--     MELEE shows while main-hand swings keep coming (PLAYER_SWING type 0),
--     until one swing time and a half second pass with none.
-- The order follows WeaponSwingTimer SixxFix (Dyre: "Just follow what
-- weaponswingtimersixfixx does for now"): a ranged answer wins first, then
-- melee. Facts only from it and from ForeverHunterDeadzone (no license in
-- either): no code is copied.
--
-- Hunters (Auto Shot known): the last half second of the ranged bar is the
-- Auto Shot cast, the red "hold still" zone. Moving in it delays the shot.
-- Its label says HOLD STILL, or STOP while you move (PLAYER_STARTED_MOVING
-- and PLAYER_STOPPED_MOVING), from one-shot timers set at each shot.
--
-- Settings live in DyresCombatToolsCharDB.swing (so in DCT's profile
-- part), repaired in place at login (ns.SanitizeSwing, from Tank.lua's
-- SanitizeDB). Show: Off (never), In combat, or Always (Dyre). Unlocked
-- frames show a sample to move, unless Show is Off.
--
-- The cast bar (Dyre, 2026-12-06: "I spend a lot of effort perfectly
-- aligning the swing timer with my cast bar to make it look "perfect". It
-- would be better if I could hide the game's and have our own drawn
-- correctly as part of the swing timer."; then "Build it"): John's own setup
-- is the look. The bar sits on the header line (it covers the range word
-- during a cast; the box edge keeps its color), the swing bars' width. The
-- header line stays while "Cast bar" is on, so nothing moves for a cast. The
-- spell name sits under it, on the first swing row ("it covers my wand/shoot
-- timer because you can't do both at the same time"); that row's plain word
-- hides then, but a red cue word (HOLD STILL, STOP, SHOOT STOPPED) wins over
-- the name. The time sits outside the box ("Cast time": right, left, inside,
-- off). The client fills the bar (UnitCastingDuration or UnitChannelDuration
-- into SetTimerDuration) and the time text (a duration text binding); casts
-- match by castBarID (never secret); no OnUpdate. "Hide the game's cast bar"
-- does what oUF and Quartz do (UnregisterAllEvents and Hide), and gives the
-- game's events back with no reload, only for a bar DCT hid.
local Swing = {}
ns.swing = Swing

Swing.SHOW_MODES = {"combat", "always", "off"}
Swing.SHOW_LABELS = {combat = "In combat", always = "Always", off = "Off (never show)"}
-- In combat by default in DCT (Dyre, 2026-11-26: DCT is on for everyone who
-- installs it; Dyre's Toolkit 2.15.1 had it Off). Tank.lua's copy from the
-- Toolkit keeps a chosen Off.
Swing.DEFAULT_SHOW = "combat"
Swing.THEME_KEYS = {"gold", "tactical"}
Swing.THEME_LABELS = {gold = "Gold and black", tactical = "Tactical black and red"}

-- Spells by Classic Era ID, used by name (the client's language, every rank).
Swing.AUTO_SHOT = 75
Swing.MELEE_PROBES = {HUNTER = {2974}}
-- The equipped ranged weapon's attack, by item subclass (Enum.ItemWeaponSubclass
-- on Classic Era: Bows 2, Guns 3, Thrown 16, Crossbow 18, Wand 19).
Swing.RANGED_BY_SUBCLASS = {[2] = 2480, [3] = 7918, [16] = 2764, [18] = 7919, [19] = 5019}
Swing.WAND = 19
-- A wand's Shoot ends when you move, anywhere in the bar, and starts again
-- only when you press it (Dyre's /dct probe_arat on his Warlock, Forever,
-- 2026-12-01: "auto-repeat off" 0.05 to 0.09 s after "move start", at +0.6
-- and +1.3 s of a 1.48 s swing; Dyre: "I pressed it"). With one press, no
-- part of the bar is safe; a spam macro starts it again (the zone below). It gets SHOOT
-- STOPPED (Dyre, 2026-12-01: "Yes, build it"): an auto-repeat stop this
-- soon after a move start, in combat, with a live enemy target, turns the
-- box red with that text until Shoot starts again, the target changes, or
-- combat ends. A stop while standing (a dead target, your own stop) is no cue.
Swing.WAND_STOP_WINDOW = 0.2
Swing.WAND_STOPPED_TEXT = "SHOOT STOPPED"
-- The wand's red zone (apancy on CurseForge, who spams a !Shoot macro; Dyre
-- offered "a custom red "don't move" zone at about 0.5s (for you, others
-- might be faster or slower)", apancy: "Essentially yes"; Dyre, 2026-12-06:
-- "Build zone now"). Dyre's spam-macro probe (Forever, Warlock, a 1.13 s
-- wand, 2026-12-06): the next shot came 0.7 to 1.1 s after the move stopped;
-- moves that stopped at +0.33 and +0.65 still gave shots at +1.37 and +1.39,
-- about as fast as the one standing gap (1.56 s). So the zone is the last
-- part of the wand's bar, in seconds the player picks (not scaled with
-- haste: it is reaction time and macro speed), with the same HOLD STILL and
-- STOP labels as the Hunter's. NOT CHECKED: a standing baseline gap with the
-- spam macro; the default is Dyre's 0.5 s.
Swing.WAND_ZONE = {min = 0.2, max = 1.0, step = 0.05, default = 0.5}
Swing.RANGED_SLOT = 18
-- Index 3 of CheckInteractDistance: about 10 yards.
Swing.NEAR_INDEX = 3
-- A change of range state waits this long, so the flicker at an edge (Wing
-- Clip flipped every 0.3 s on the melee edge in client) does not blink the box.
Swing.SETTLE = 0.15
-- Auto Shot's cast at the end of each ranged swing: 0.5 s at the weapon's
-- own speed, scaled with ranged haste (0.5 x this swing / the weapon's base
-- speed; WeaponSwingTimer SixxFix's Forever finding, Dyre: "Yes, both").
-- Without a base speed, 0.5 s.
Swing.HOLD = 0.5
-- Clip zones (Dyre, 2026-11-24: "What about the aimed shot/sniper shot
-- clipping zones?", then "Build it now"): for each cast-time shot you know,
-- the part of the ranged bar where starting it overlaps Auto Shot's cast,
-- from (swing - HOLD - cast time) up to the red zone. Cast times are read
-- live (C_Spell.GetSpellInfo castTime, haste included) at each ranged swing.
-- Aimed Shot (Classic Era ID 19434; Forever: trainable at 20, a 2 s cast,
-- TalentsForeverBook) and Sniper Shot (Forever talent, 1310687). NOT CHECKED
-- IN CLIENT: the rule assumes Era's behavior, where a late cast pushes the
-- next Auto Shot back; Dyre's Hunter is below level 20 (TESTING.md).
Swing.CLIP_SPELLS = {19434, 1310687}
local CLIP_COLORS = {{1, 0.5, 0.05, 0.5}, {1, 0.78, 0.2, 0.45}}
-- After the last main-hand swing, MELEE (without a melee check) holds this
-- much longer than the swing.
Swing.MELEE_GRACE = 0.5

Swing.STATE_TEXT = {range = "RANGE", melee = "MELEE", deadzone = "DEAD ZONE", close = "TOO CLOSE", far = "TOO FAR"}
Swing.GOOD = {range = true, melee = true}
local GREEN, RED = {0.15, 0.9, 0.25}, {0.95, 0.15, 0.1}

Swing.THEMES = {
    gold = {
        background = {0, 0, 0, 0.7}, border = {1, 0.82, 0}, text = {1, 0.82, 0},
        bars = {[0] = {0.85, 0.65, 0.2}, [1] = {0.7, 0.52, 0.18}, [2] = {0.95, 0.88, 0.45}},
        texture = "Interface\\TargetingFrame\\UI-StatusBar",
        edge = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12, inset = 3,
        -- The cast bar uses the game's own cast bar fill art.
        castAtlas = true,
    },
    tactical = {
        background = {0.03, 0.03, 0.03, 0.85}, border = {0.55, 0.05, 0.05}, text = {0.95, 0.22, 0.2},
        bars = {[0] = {0.72, 0.1, 0.1}, [1] = {0.52, 0.08, 0.08}, [2] = {0.78, 0.78, 0.78}},
        texture = "Interface\\Buttons\\WHITE8X8",
        edge = "Interface\\Buttons\\WHITE8X8", edgeSize = 2, inset = 2,
        -- Rounded corners (Dyre, 2026-12-06: "The "tactical" skin with the red
        -- border; it's corners need to be rounded"): two 9-slice textures,
        -- else the square Backdrop edge above.
        rounded = true,
        -- At rest: grey, because the theme's own edge looks like "out of range".
        restBorder = {0.3, 0.3, 0.3},
    },
}
-- The rounded Tactical frame: scripts/make_tactical_frame.py draws both (32
-- x 32, a 6 px radius, a 2 px border); the slice margin is the corner part.
Swing.TACTICAL_SLICE = 8
Swing.TACTICAL_TEXTURES = {fill = "Interface\\AddOns\\DyresCombatTools\\Textures\\TacticalFill",
    edge = "Interface\\AddOns\\DyresCombatTools\\Textures\\TacticalEdge"}

-- The cast bar. Its colors and art by kind are the game's (CastingBarFrame.lua
-- CastingBarTypeInfo): yellow casts, green channels, grey when it cannot be
-- interrupted, red when interrupted or failed.
Swing.CAST_TIME_MODES = {"right", "left", "inside", "off"}
Swing.CAST_TIME_LABELS = {right = "Right of the swing timer", left = "Left of the swing timer",
    inside = "Inside the cast bar", off = "Off"}
Swing.CAST_COLORS = {cast = {1, 0.7, 0}, channel = {0, 1, 0}, locked = {0.7, 0.7, 0.7}, failed = {1, 0, 0}}
Swing.CAST_ATLAS = {cast = "ui-castingbar-filling-standard", channel = "ui-castingbar-filling-channel",
    locked = "ui-castingbar-uninterruptable", failed = "ui-castingbar-interrupted"}
Swing.CAST_SPARK_ATLAS = "ui-castingbar-pip"
Swing.CAST_SPARK_FILE = "Interface\\CastingBar\\UI-CastingBar-Spark"
-- A finished cast stays full this long; an interrupted or failed one, red, this long.
Swing.CAST_DONE_HOLD = 0.3
Swing.CAST_FAIL_HOLD = 1
-- Room for the inside cast time, when it shares the name's line.
Swing.CAST_INSIDE_TIME = 36
Swing.CAST_SAMPLE = {name = "Cast bar", time = "1.5 s"}
-- The game's player cast bar's events (CastingBarFrame.lua SetUnit), for
-- ours and to give the game's bar back.
Swing.CAST_EVENTS = {"UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
    "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_START",
    "UNIT_SPELLCAST_EMPOWER_UPDATE", "UNIT_SPELLCAST_EMPOWER_STOP", "UNIT_SPELLCAST_INTERRUPTIBLE",
    "UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED"}
Swing.GAME_CAST_BARS = {"PlayerCastingBarFrame", "GamepadPlayerCastingBarFrame"}
local HOLD_COLOR = {0.95, 0.1, 0.1, 0.55}
local ROW_LABELS = {[0] = "Main hand", [1] = "Off hand", [2] = "Ranged"}

-- Layout, in widget units at 100%.
Swing.WIDTH = {min = 120, max = 400, step = 10, default = 220}
local PAD, ROW_HEIGHT, ROW_GAP, HEADER_HEIGHT = 6, 12, 3, 14

local function OneOf(value, choices, default)
    for _, choice in ipairs(choices) do
        if value == choice then
            return value
        end
    end
    return default
end

local function Flag(value, default)
    if type(value) == "boolean" then
        return value
    end
    return default
end

-- Opacity in and out of combat (Dyre, 2026-11-24: "opacity settings for in
-- and out of combat (if someone sets show always)"): whole percent on steps
-- of 5, 10 to 100; else 100.
Swing.OPACITY = {min = 10, max = 100, step = 5, default = 100}
function Swing.SanitizeOpacity(value)
    local range = Swing.OPACITY
    if type(value) ~= "number" or value ~= value then
        return range.default
    end
    value = range.min + math.floor((value - range.min) / range.step + 0.5) * range.step
    return math.max(range.min, math.min(range.max, value))
end

-- The wand zone in seconds on steps of 0.05 (two decimals), 0.2 to 1.0; else 0.5.
function Swing.SanitizeWandZone(value)
    local range = Swing.WAND_ZONE
    if type(value) ~= "number" or value ~= value then
        return range.default
    end
    local steps = math.floor((value - range.min) / range.step + 0.5)
    value = tonumber(string.format("%.2f", range.min + steps * range.step))
    return math.max(range.min, math.min(range.max, value))
end

-- Ranged first for the classes whose melee is a last resort (Dyre: "If the
-- class is a Hunter (or I supposed a caster: Mage, Warlock, Priest) let's
-- always put the ranged timer on top"). The class orders rows only; it never
-- turns a feature on or off.
Swing.RANGED_FIRST = {HUNTER = true, MAGE = true, WARLOCK = true, PRIEST = true}
-- A bar in use stays this long after its swing ends (Dyre: "hide/show the
-- timer bars that aren't being used and have the widget grow/shrink").
Swing.LINGER = 2

-- In place, so a widget's store (db.frame) and a profile's write keep the
-- same table.
function ns.SanitizeSwing(db)
    db = type(db) == "table" and db or {}
    db.show = OneOf(db.show, Swing.SHOW_MODES, Swing.DEFAULT_SHOW)
    db.range = Flag(db.range, true)
    db.hold = Flag(db.hold, true)
    db.theme = OneOf(db.theme, Swing.THEME_KEYS, "gold")
    db.combatOpacity = Swing.SanitizeOpacity(db.combatOpacity)
    db.idleOpacity = Swing.SanitizeOpacity(db.idleOpacity)
    db.inUse = Flag(db.inUse, true)
    db.clip = Flag(db.clip, true)
    db.wandZone = Swing.SanitizeWandZone(db.wandZone)
    db.castBar = Flag(db.castBar, false)
    db.castTime = OneOf(db.castTime, Swing.CAST_TIME_MODES, "right")
    db.hideGameCastBar = Flag(db.hideGameCastBar, false)
    if type(db.frame) ~= "table" then
        db.frame = {}
    end
    return db
end

local function DB()
    local db = DTT.db.swing
    if type(db) ~= "table" then
        db = ns.SanitizeSwing(nil)
        DTT.db.swing = db
    end
    return db
end
Swing.DB = DB

local function IsSecret(value)
    return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function Now()
    return type(GetTime) == "function" and GetTime() or 0
end

-- From PLAYER_REGEN_DISABLED and _ENABLED: InCombatLockdown is still false
-- while PLAYER_REGEN_DISABLED runs.
local inCombat = false

local function InCombat()
    return inCombat
end

local function SpellName(identifier)
    if type(identifier) == "string" then
        return identifier
    end
    if type(identifier) ~= "number" then
        return nil
    end
    local read = type(C_Spell) == "table" and C_Spell.GetSpellName or rawget(_G, "GetSpellInfo")
    if type(read) ~= "function" then
        return nil
    end
    local name = read(identifier)
    if type(name) == "string" and not IsSecret(name) then
        return name
    end
end

-- The spell's name when the player knows it (any rank), else nil.
function Swing.Known(id)
    local name = SpellName(id)
    if not name then
        return nil
    end
    local book = rawget(_G, "C_SpellBook")
    if type(book) == "table" and type(book.FindSpellBookSlotForSpell) == "function" then
        local ok, slot = pcall(book.FindSpellBookSlotForSpell, name)
        if ok and slot ~= nil and not IsSecret(slot) then
            return name
        end
    end
    if type(IsPlayerSpell) == "function" and IsPlayerSpell(id) == true then
        return name
    end
    if type(book) == "table" and type(book.IsSpellKnown) == "function" and book.IsSpellKnown(id) == true then
        return name
    end
end

-- The equipped ranged weapon's item subclass, or nil.
function Swing.RangedSubclass()
    if type(GetInventoryItemID) ~= "function" then
        return nil
    end
    local item = GetInventoryItemID("player", Swing.RANGED_SLOT)
    if type(item) ~= "number" then
        return nil
    end
    local info = type(C_Item) == "table" and C_Item.GetItemInfoInstant or rawget(_G, "GetItemInfoInstant")
    if type(info) ~= "function" then
        return nil
    end
    local subclass = select(7, info(item))
    if type(subclass) == "number" then
        return subclass
    end
end

-- The equipped ranged weapon's base speed from its tooltip's Speed line (the
-- game's own label, SPEED), cached per item; nil when it cannot be read.
local baseSpeeds = {}

local function SpeedIn(text)
    if type(text) ~= "string" or IsSecret(text) then
        return nil
    end
    local label = type(SPEED) == "string" and SPEED or "Speed"
    local start = text:find(label, 1, true)
    local number = start and text:match("(%d+[%.,]%d+)", start)
    return number and tonumber((number:gsub(",", ".")))
end

function Swing.RangedBaseSpeed()
    if type(GetInventoryItemID) ~= "function" then
        return nil
    end
    local item = GetInventoryItemID("player", Swing.RANGED_SLOT)
    if type(item) ~= "number" then
        return nil
    end
    if baseSpeeds[item] ~= nil then
        return baseSpeeds[item] or nil
    end
    local info = rawget(_G, "C_TooltipInfo")
    local data = type(info) == "table" and type(info.GetItemByID) == "function" and info.GetItemByID(item)
    local speed
    if type(data) == "table" then
        if type(TooltipUtil) == "table" and type(TooltipUtil.SurfaceArgs) == "function" then
            TooltipUtil.SurfaceArgs(data)
        end
        for _, line in ipairs(type(data.lines) == "table" and data.lines or {}) do
            speed = SpeedIn(line.rightText) or SpeedIn(line.leftText)
            if speed then
                break
            end
        end
    end
    if speed and speed > 0 then
        baseSpeeds[item] = speed
    elseif type(data) == "table" then
        -- Read, but no Speed line: do not ask again for this item.
        baseSpeeds[item] = false
    end
    return speed and speed > 0 and speed or nil
end

-- A wand in the ranged slot and no Auto Shot (a Hunter with a wand keeps Auto Shot's rules).
function Swing.WandUser()
    return Swing.Known(Swing.AUTO_SHOT) == nil and Swing.RangedSubclass() == Swing.WAND
end

-- The red zone for a ranged swing of this length: Auto Shot's cast, or the
-- wand zone the player picked.
function Swing.HoldTime(duration)
    local base = not Swing.WandUser() and Swing.RangedBaseSpeed()
    local hold = Swing.WandUser() and DB().wandZone or Swing.HOLD
    if base and type(duration) == "number" and duration > 0 then
        hold = Swing.HOLD * duration / base
    end
    if type(duration) == "number" and duration > 0 then
        hold = math.min(hold, duration)
    end
    return hold
end

-- The range state from what is known now (a pure rule, tested on its own).
-- s.hostile: a live enemy target; s.ranged, s.melee: true, false, or nil (no
-- answer); s.meleeProbe: the class has a melee check; s.deadZone: the ranged
-- attack has a minimum range; s.near(): the target within about 10 yards
-- (read only when needed); s.recentMelee: a main-hand swing just now.
function Swing.RangeState(s)
    if not s.hostile then
        return nil
    end
    if s.ranged == true then
        return "range"
    end
    if s.melee == true then
        return "melee"
    end
    if not s.meleeProbe and s.recentMelee then
        return "melee"
    end
    if s.ranged == false then
        if s.deadZone and s.near() then
            return s.meleeProbe and "deadzone" or "close"
        end
        return "far"
    end
    if s.melee == false then
        return "far"
    end
    return nil
end

-- State --------------------------------------------------------------------------------

local widget, events
local rows = {}
local probes = {}
local shown, pending, settleTimer
local lastMelee, meleeTimer
local holding, moving, holdTimers = false, false, {}
local wandStopped, moveStartAt = false, nil
-- The ranged bar restarted by a melee swing (grey until the next shot).
local rangedReset = false
local RESET_COLOR = {0.55, 0.55, 0.55}
local lastRanged
local ohSeen = false
-- Per swing type: the time its row stops being in use, and the one-shot
-- timer that shrinks the frame then.
local activeUntil, activeTimers = {}, {}
-- The cast bar: the cast shown ({id, channel, look, ending}), its clear
-- timer, its event frame, its time text binding, the probe, the swing row
-- the name sits on, and the game's bars DCT hid (frame -> true).
local castState, castTimer, castEvents, castBinding
local castProbeOn, castWasWanted = false, false
local castRow
local hiddenBars = {}

local function Cancel(timer)
    if timer and type(timer.Cancel) == "function" then
        timer:Cancel()
    end
end

local function NewTimer(seconds, callback)
    if type(C_Timer) == "table" and type(C_Timer.NewTimer) == "function" then
        return C_Timer.NewTimer(seconds, callback)
    end
end

local function EventExists(event)
    return DTT.EventExists(event)
end

function Swing.Theme()
    return Swing.THEMES[DB().theme] or Swing.THEMES.gold
end

local function Unlocked()
    return ns.IsUnlocked()
end

local function BarsAvailable()
    return Swing.barsAvailable == true
end

local function RangeAvailable()
    return Swing.rangeAvailable == true
end

local function RangeWanted()
    local db = DB()
    return RangeAvailable() and db.range and db.show ~= "off"
end

-- Forever: the client fills a bar from a duration object (no OnUpdate).
-- Classic Era has no PLAYER_SWING and no such fill, so no cast bar there.
local function CastAvailable()
    return Swing.castAvailable == true
end

local function CastWanted()
    local db = DB()
    return CastAvailable() and db.castBar == true and db.show ~= "off"
end
Swing.CastWanted = CastWanted

-- A cast, its end, or the unlocked sample.
local function CastShowing()
    return CastWanted() and (castState ~= nil or Unlocked())
end
Swing.CastShowing = CastShowing

function Swing.Visible()
    local db = DB()
    if db.show == "off" then
        return false
    end
    -- In combat mode, also while you cast out of combat: with the game's bar
    -- hidden, a cast before the pull shows nowhere else.
    return Unlocked() or db.show == "always" or (db.show == "combat" and InCombat())
        or (db.show == "combat" and castState ~= nil and CastWanted())
end

local function HoldWanted()
    return DB().hold and (Swing.Known(Swing.AUTO_SHOT) ~= nil or Swing.WandUser())
end

-- The wand cue shares the hold-still switch; never with Auto Shot known.
local function WandCueWanted()
    return DB().hold and DB().show ~= "off" and Swing.WandUser()
end

function Swing.WandStopped()
    return wandStopped
end

-- Range checks -----------------------------------------------------------------------

local function EnableCheck(name, enable)
    if type(C_Spell) == "table" and type(C_Spell.EnableSpellRangeCheck) == "function" then
        C_Spell.EnableSpellRangeCheck(name, enable)
    end
end

-- The checks this character wants now: its melee spell, and Auto Shot or the
-- equipped ranged weapon's shoot spell. Old ones are turned off.
function Swing.SetupProbes()
    local wanted = {}
    if RangeWanted() then
        local class = DTT.classFile
        for _, id in ipairs(Swing.MELEE_PROBES[class] or {}) do
            local name = Swing.Known(id)
            if name then
                wanted[name] = "melee"
            end
        end
        local ranged = Swing.Known(Swing.AUTO_SHOT)
        local subclass = Swing.RangedSubclass()
        if not ranged and subclass and Swing.RANGED_BY_SUBCLASS[subclass] then
            ranged = Swing.Known(Swing.RANGED_BY_SUBCLASS[subclass])
        end
        if ranged then
            wanted[ranged] = "ranged"
        end
        Swing.deadZone = ranged ~= nil and subclass ~= Swing.WAND
    end
    for name in pairs(probes) do
        if not wanted[name] then
            EnableCheck(name, false)
            probes[name] = nil
        end
    end
    for name, kind in pairs(wanted) do
        if not probes[name] or probes[name].kind ~= kind then
            probes[name] = {kind = kind, inRange = nil}
            EnableCheck(name, true)
        end
    end
end

function Swing.Probes()
    return probes
end

local function Answer(kind)
    local answer
    for _, probe in pairs(probes) do
        if probe.kind == kind and probe.inRange ~= nil then
            answer = answer or probe.inRange
        end
    end
    return answer
end

local function HasProbe(kind)
    for _, probe in pairs(probes) do
        if probe.kind == kind then
            return true
        end
    end
    return false
end

local function Hostile()
    if type(UnitExists) ~= "function" or not UnitExists("target") then
        return false
    end
    if type(UnitCanAttack) == "function" then
        local can = UnitCanAttack("player", "target")
        if IsSecret(can) or not can then
            return false
        end
    end
    if type(UnitIsDeadOrGhost) == "function" then
        local dead = UnitIsDeadOrGhost("target")
        if not IsSecret(dead) and dead then
            return false
        end
    end
    return true
end

local function Near()
    if type(CheckInteractDistance) ~= "function" then
        return false
    end
    local near = CheckInteractDistance("target", Swing.NEAR_INDEX)
    return not IsSecret(near) and near == true
end

local function RecentMelee()
    return lastMelee ~= nil and Now() - lastMelee.at <= lastMelee.duration + Swing.MELEE_GRACE
end

function Swing.CurrentState()
    if not RangeWanted() then
        return nil
    end
    return Swing.RangeState({
        hostile = Hostile(),
        ranged = Answer("ranged"),
        melee = Answer("melee"),
        meleeProbe = HasProbe("melee"),
        deadZone = Swing.deadZone == true,
        near = Near,
        recentMelee = RecentMelee(),
    })
end

function Swing.ShownState()
    return shown
end

local Paint

-- A new state waits SETTLE seconds; one that comes back in time cancels it.
function Swing.Evaluate()
    local state = Swing.CurrentState()
    if state == shown then
        Cancel(settleTimer)
        settleTimer, pending = nil, nil
        return
    end
    if state == pending and settleTimer then
        return
    end
    Cancel(settleTimer)
    pending = state
    settleTimer = NewTimer(Swing.SETTLE, function()
        settleTimer, pending = nil, nil
        shown = Swing.CurrentState()
        Swing.Refresh()
    end)
    if not settleTimer then
        pending = nil
        shown = state
        Swing.Refresh()
    end
end

local function OnRangeUpdate(spell, inRange, checksRange)
    if IsSecret(spell) or IsSecret(inRange) or IsSecret(checksRange) then
        return
    end
    local name = SpellName(spell)
    local probe = name and probes[name]
    if not probe then
        return
    end
    if checksRange == true then
        probe.inRange = inRange == true
    else
        probe.inRange = nil
    end
    Swing.Evaluate()
end

-- Swing bars -------------------------------------------------------------------------

-- The rows top to bottom: ranged first for a class whose melee is a last
-- resort, else main hand, off hand, ranged.
function Swing.RowOrder()
    if Swing.RANGED_FIRST[DTT.classFile] then
        return {2, 0, 1}
    end
    return {0, 1, 2}
end

local function HasRanged()
    return Swing.RangedSubclass() ~= nil or lastRanged ~= nil
end

-- A row the character can use at all: main hand always, off hand once it
-- swung (until equipment changes), ranged with a ranged weapon.
local function RowPossible(swingType)
    if swingType == 0 then
        return true
    elseif swingType == 1 then
        return ohSeen
    end
    return HasRanged()
end

-- A swing of this type is running or just ended (LINGER).
local function Active(swingType)
    local until_ = activeUntil[swingType]
    return until_ ~= nil and Now() < until_
end

-- The row always shown: ranged for a ranged-first class with a ranged
-- weapon, else main hand.
function Swing.PrimaryRow()
    if Swing.RANGED_FIRST[DTT.classFile] and HasRanged() then
        return 2
    end
    return 0
end

local function InUse(swingType)
    if Active(swingType) then
        return true
    end
    -- In melee range: the main hand row too (Dyre: a Hunter "sees the ranged
    -- timer bar, unless he gets into melee range").
    return swingType == 0 and shown == "melee"
end

local function RowShown(swingType)
    if not BarsAvailable() or not RowPossible(swingType) and not Unlocked() then
        return false
    end
    if Unlocked() or not DB().inUse then
        return true
    end
    -- The primary row always; the others while in use.
    return swingType == Swing.PrimaryRow() or InUse(swingType)
end

-- Out of combat with nothing to tell: no enemy target (no range state) and no
-- swing running. The box is then only the bars, with no empty line above them.
local function Resting()
    return not Unlocked() and not InCombat() and shown == nil
        and not (Active(0) or Active(1) or Active(2))
end
Swing.Resting = Resting

local function ShownRows()
    local list = {}
    for _, swingType in ipairs(Swing.RowOrder()) do
        if rows[swingType] and RowShown(swingType) then
            list[#list + 1] = swingType
        end
    end
    return list
end
Swing.ShownRows = ShownRows

-- The header line holds the range word and the cast bar; it stays while the
-- cast bar is on, so a cast never moves the swing bars. At rest there is no
-- header line: a cast takes the first bar's place (Layout), so the box keeps
-- its size then too. Without bars (Classic Era) the line stays.
local function HeaderShown()
    return (RangeWanted() or CastWanted()) and not (Resting() and #ShownRows() > 0)
end

local function Measure()
    local count = #ShownRows()
    local height = 2 * PAD + count * ROW_HEIGHT + math.max(0, count - 1) * ROW_GAP
    if HeaderShown() then
        height = height + HEADER_HEIGHT + ROW_GAP
    end
    local width = widget and widget:GetSetting("width") or Swing.WIDTH.default
    return width, height
end

local function SetColor(texture, color)
    if texture and color then
        texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    end
end

local function HoldWidth(duration)
    local row = rows[2]
    if not row or type(duration) ~= "number" or duration <= 0 then
        return 0
    end
    return row.width * math.min(1, Swing.HoldTime(duration) / duration)
end

-- A known spell's cast time in seconds, or nil (unknown, instant, secret).
function Swing.CastTime(id)
    local name = Swing.Known(id)
    local info = name and type(C_Spell) == "table" and type(C_Spell.GetSpellInfo) == "function"
        and C_Spell.GetSpellInfo(name)
    local cast = type(info) == "table" and info.castTime
    if IsSecret(cast) or type(cast) ~= "number" or cast ~= cast or cast <= 0 then
        return nil
    end
    return cast / 1000
end

-- The clip zones' widths in bar pixels for a ranged swing, by CLIP_SPELLS
-- order (0 for a shot not known or instant): from (swing - HOLD - cast) to
-- the red zone, at most the whole bar before it.
function Swing.ClipWidths(duration, barWidth)
    local widths = {}
    for index, id in ipairs(Swing.CLIP_SPELLS) do
        local cast = Swing.CastTime(id)
        local free = duration - Swing.HoldTime(duration)
        if cast and free > 0 then
            widths[index] = barWidth * math.min(cast, free) / duration
        else
            widths[index] = 0
        end
    end
    return widths
end

local function PlaceHold()
    local row = rows[2]
    if not row then
        return
    end
    -- Out of combat only while a shot's bar runs: on an empty bar the zones
    -- mean nothing.
    local wanted = HoldWanted() and (InCombat() or Active(2) or Unlocked())
    local width = HoldWidth(lastRanged)
    if wanted and width > 0 then
        row.hold:SetWidth(width)
        row.hold:Show()
    else
        row.hold:Hide()
    end
    local widths = (wanted and DB().clip and type(lastRanged) == "number" and lastRanged > 0)
        and Swing.ClipWidths(lastRanged, row.width) or {}
    for index, zone in ipairs(row.clips) do
        local clip = widths[index] or 0
        zone:ClearAllPoints()
        if clip > 0 then
            zone:SetPoint("TOPRIGHT", row.bar, "TOPRIGHT", -width, 0)
            zone:SetPoint("BOTTOMRIGHT", row.bar, "BOTTOMRIGHT", -width, 0)
            zone:SetWidth(clip)
            zone:Show()
        else
            zone:Hide()
        end
    end
end

local function RowLabel(swingType)
    if swingType == 2 and wandStopped then
        return Swing.WAND_STOPPED_TEXT
    end
    if swingType == 2 and holding then
        return moving and "STOP" or "HOLD STILL"
    end
    return ROW_LABELS[swingType]
end

local function AtlasExists(atlas)
    local texture = rawget(_G, "C_Texture")
    if type(texture) ~= "table" or type(texture.GetAtlasInfo) ~= "function" then
        return false
    end
    local info = texture.GetAtlasInfo(atlas)
    return type(info) == "table"
end

-- The spark rides the fill's right edge by an anchor, so the client moves it
-- with the fill (no OnUpdate). Without a fill texture to anchor to, no spark.
local function AnchorSpark()
    local spark, bar = widget.castSpark, widget.castBar
    if not spark then
        return
    end
    spark:ClearAllPoints()
    local fill = type(bar.GetStatusBarTexture) == "function" and bar:GetStatusBarTexture()
    if type(fill) == "table" then
        spark:SetPoint("CENTER", fill, "RIGHT", 0, 0)
        widget.sparkAnchored = true
    else
        widget.sparkAnchored = false
    end
end

-- The game's art on the Gold theme when the client has it, else the theme's
-- texture in the game's color.
local function SetCastLook(look)
    local theme, bar = Swing.Theme(), widget.castBar
    local atlas = theme.castAtlas and Swing.CAST_ATLAS[look]
    if atlas and AtlasExists(atlas) then
        bar:SetStatusBarTexture(atlas)
        bar:SetStatusBarColor(1, 1, 1, 1)
    else
        local color = Swing.CAST_COLORS[look] or Swing.CAST_COLORS.cast
        bar:SetStatusBarTexture(theme.texture)
        bar:SetStatusBarColor(color[1], color[2], color[3], 1)
    end
    widget.castLook = look
    AnchorSpark()
end

-- A name may be secret: the client shows it through SetFormattedText; it is
-- never compared or read here.
local function SetCastName(text)
    local name = widget.castName
    if IsSecret(text) then
        name:SetFormattedText("%s", text)
    elseif type(text) == "string" then
        name:SetText(text)
    else
        name:SetText("")
    end
end

-- The cast bar, the name, the time, and which texts give way.
local function PaintCast()
    if not widget or not widget.cast then
        return
    end
    local showing = CastShowing()
    local sample = showing and castState == nil
    widget.cast:SetShown(showing)
    widget.header:SetShown(HeaderShown() and not showing)
    -- A red cue word on the row under the bar wins over the name.
    local cue = castRow == 2 and (holding or wandStopped)
    widget.castName:SetShown(showing and castRow ~= nil and not cue)
    for swingType = 0, 2 do
        local row = rows[swingType]
        if row then
            row.label:SetShown(not (showing and swingType == castRow and not cue))
            -- At rest the cast bar is in the first bar's place.
            row.frame:SetShown(RowShown(swingType)
                and not (showing and swingType == castRow and not HeaderShown()))
        end
    end
    local running = sample or (castState ~= nil and not castState.ending)
    if sample then
        widget.castBar:SetMinMaxValues(0, 1)
        widget.castBar:SetValue(0.6)
        SetCastName(Swing.CAST_SAMPLE.name)
        widget.castTime:SetText(Swing.CAST_SAMPLE.time)
        SetCastLook("cast")
    elseif castState then
        SetCastLook(castState.look)
    end
    widget.castTime:SetShown(showing and running and DB().castTime ~= "off" and (sample or castBinding ~= nil))
    if widget.castSpark then
        widget.castSpark:SetShown(showing and running and widget.sparkAnchored == true)
    end
end

local function PaintRows()
    local theme = Swing.Theme()
    for swingType = 0, 2 do
        local row = rows[swingType]
        if row then
            row.bar:SetStatusBarTexture(theme.texture)
            local color = (swingType == 2 and rangedReset) and RESET_COLOR or theme.bars[swingType]
            row.bar:SetStatusBarColor(color[1], color[2], color[3], 1)
            row.label:SetText(RowLabel(swingType))
            if swingType == 2 and (holding or wandStopped) then
                row.label:SetTextColor(RED[1], RED[2], RED[3])
            else
                row.label:SetTextColor(1, 1, 1)
            end
        end
    end
    PaintCast()
end

-- The time outside the box on the right (the game's font and offset), on
-- the left, small inside the bar's right end, or nowhere. Never moved by
-- reading where the box is.
local function PlaceCastTime()
    local time, bar = widget.castTime, widget.cast
    local mode = DB().castTime
    time:ClearAllPoints()
    local large, small = rawget(_G, "GameFontHighlightLarge"), rawget(_G, "GameFontHighlightSmall")
    if mode == "inside" then
        if small then
            time:SetFontObject(small)
        end
        time:SetPoint("RIGHT", bar, "RIGHT", -3, 0)
    else
        if large then
            time:SetFontObject(large)
        end
        if mode == "left" then
            time:SetPoint("RIGHT", bar, "LEFT", -(PAD + 10), 0)
        else
            time:SetPoint("LEFT", bar, "RIGHT", PAD + 10, 0)
        end
    end
end

local function Layout(width)
    if not widget or not widget.cast then
        return
    end
    -- From the setting, not GetWidth: reading a placed frame's geometry makes
    -- the client lay out pending frames inside our call (Widgets.lua rule).
    width = width or widget:GetSetting("width") or Swing.WIDTH.default
    local barWidth = math.max(1, width - 2 * PAD)
    local top = -PAD
    widget.handle:ClearAllPoints()
    widget.handle:SetPoint("TOPLEFT", widget, "TOPLEFT", 0, 0)
    widget.handle:SetPoint("TOPRIGHT", widget, "TOPRIGHT", 0, 0)
    widget.handle:SetHeight(PAD + (HeaderShown() and HEADER_HEIGHT or ROW_HEIGHT))
    widget.header:ClearAllPoints()
    widget.cast:ClearAllPoints()
    if HeaderShown() then
        widget.header:SetPoint("TOP", widget, "TOP", 0, top)
        -- The cast bar on the header line, centered in it, the bars' width.
        widget.cast:SetPoint("TOPLEFT", widget, "TOPLEFT", PAD, top - (HEADER_HEIGHT - ROW_HEIGHT) / 2)
        widget.cast:SetSize(barWidth, ROW_HEIGHT)
        top = top - HEADER_HEIGHT - ROW_GAP
    end
    castRow = nil
    for _, swingType in ipairs(Swing.RowOrder()) do
        local row = rows[swingType]
        if row then
            row.frame:ClearAllPoints()
            if RowShown(swingType) then
                row.frame:SetPoint("TOPLEFT", widget, "TOPLEFT", PAD, top)
                row.frame:SetSize(barWidth, ROW_HEIGHT)
                row.width = barWidth
                row.frame:Show()
                top = top - ROW_HEIGHT - ROW_GAP
                castRow = castRow or swingType
            else
                row.frame:Hide()
            end
        end
    end
    -- The name on the first swing row, as the game's text sits under its bar.
    widget.castName:ClearAllPoints()
    if castRow then
        widget.castName:SetPoint("CENTER", rows[castRow].frame, "CENTER", 0, 0)
        local nameWidth = barWidth
        if not HeaderShown() then
            widget.cast:SetPoint("TOPLEFT", widget, "TOPLEFT", PAD, -PAD)
            widget.cast:SetSize(barWidth, ROW_HEIGHT)
            -- The name and an inside time share this line.
            if DB().castTime == "inside" then
                nameWidth = math.max(1, barWidth - 2 * Swing.CAST_INSIDE_TIME)
            end
        end
        widget.castName:SetWidth(nameWidth)
    end
    PlaceCastTime()
    PlaceHold()
    PaintCast()
end
Swing.CastRow = function() return castRow end

-- The box, the state text, and the bars' colors.
function Paint()
    if not widget then
        return
    end
    local theme = Swing.Theme()
    local state = shown
    if Unlocked() and state == nil and RangeWanted() then
        state = "range"
    end
    local border = Resting() and theme.restBorder or theme.border
    if state then
        border = Swing.GOOD[state] and GREEN or RED
    end
    local text = state and Swing.STATE_TEXT[state] or ""
    if wandStopped then
        border, text = RED, Swing.WAND_STOPPED_TEXT
    end
    widget.box:SetBackdropColor(theme.background[1], theme.background[2], theme.background[3],
        theme.background[4])
    widget.box:SetBackdropBorderColor(border[1], border[2], border[3], 1)
    -- The rounded Tactical frame takes the same two colors.
    SetColor(widget.boxFill, theme.background)
    SetColor(widget.boxEdge, {border[1], border[2], border[3], 1})
    widget.header:SetText(text)
    if state or wandStopped then
        widget.header:SetTextColor(border[1], border[2], border[3])
    else
        widget.header:SetTextColor(theme.text[1], theme.text[2], theme.text[3])
    end
    PaintRows()
end

local function ApplyTheme()
    if not widget then
        return
    end
    local theme = Swing.Theme()
    local rounded = Swing.Rounded()
    if rounded then
        -- No Backdrop: its color calls then do nothing (Backdrop.lua).
        if type(widget.box.ClearBackdrop) == "function" then
            widget.box:ClearBackdrop()
        elseif type(widget.box.SetBackdrop) == "function" then
            widget.box:SetBackdrop(nil)
        end
    elseif type(widget.box.SetBackdrop) == "function" then
        widget.box:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = theme.edge,
            edgeSize = theme.edgeSize, insets = {left = theme.inset, right = theme.inset, top = theme.inset,
            bottom = theme.inset}})
    end
    widget.boxFill:SetShown(rounded)
    widget.boxEdge:SetShown(rounded)
    Paint()
end

-- The Tactical theme's rounded frame, where the client draws 9-slices; else
-- the square Backdrop edge.
function Swing.Rounded()
    return Swing.Theme().rounded == true and widget ~= nil and widget.sliced == true
end

-- Shows, hides, and resizes from what is wanted now.
function Swing.Refresh()
    if not widget then
        return
    end
    local width, height = Measure()
    widget:SetContentSize(width, height, "TOP")
    Layout()
    widget:SetShown(Swing.Visible())
    Swing.ApplyOpacity()
    Paint()
end

-- In combat, out of combat, or full while unlocked (to place it).
function Swing.Opacity()
    if Unlocked() then
        return 1
    end
    local db = DB()
    return (InCombat() and db.combatOpacity or db.idleOpacity) / 100
end

function Swing.ApplyOpacity()
    if widget then
        widget:SetAlpha(Swing.Opacity())
    end
end

local function SampleBars()
    for swingType = 0, 2 do
        local row = rows[swingType]
        if row then
            row.bar:SetMinMaxValues(0, 1)
            row.bar:SetValue(0.35 + 0.2 * swingType)
        end
    end
end

local function ClearBars()
    for swingType = 0, 2 do
        local row = rows[swingType]
        if row then
            row.bar:SetMinMaxValues(0, 1)
            row.bar:SetValue(0)
        end
    end
end

local function LeaveHold()
    holding = false
    PaintRows()
end

local function EnterHold()
    holding = true
    PaintRows()
end

local function SetWandStopped(on)
    on = on == true
    if wandStopped ~= on then
        wandStopped = on
        Paint()
    end
end

-- STOP_AUTOREPEAT_SPELL: a wand's Shoot ended. A cue only when a move just
-- started, in combat, with a live enemy target.
local function OnAutoRepeatStop()
    if WandCueWanted() and InCombat() and moving and moveStartAt
            and Now() - moveStartAt <= Swing.WAND_STOP_WINDOW and Hostile() then
        SetWandStopped(true)
    end
end

local function StartBar(row, duration)
    local make = type(C_DurationUtil) == "table" and C_DurationUtil.CreateDuration
    if type(make) ~= "function" or type(row.bar.SetTimerDuration) ~= "function" then
        return false
    end
    local timer = make()
    timer:SetTimeFromStart(Now(), duration)
    row.bar:SetTimerDuration(timer)
    return true
end

local function StopHold()
    for _, timer in ipairs(holdTimers) do
        Cancel(timer)
    end
    holdTimers = {}
    LeaveHold()
end

-- Combat ended: the bars empty, and no swing counts as running.
local function EndSwings()
    for swingType = 0, 2 do
        Cancel(activeTimers[swingType])
        activeTimers[swingType], activeUntil[swingType] = nil, nil
    end
    StopHold()
    ClearBars()
end

-- The hold-still label's two one-shot timers for a ranged swing starting now.
local function StartHold(duration)
    StopHold()
    if HoldWanted() then
        holdTimers[1] = NewTimer(math.max(0, duration - Swing.HoldTime(duration)), EnterHold)
        holdTimers[2] = NewTimer(duration, LeaveHold)
    end
end

-- PLAYER_SWING: a bar starts over. Secret or odd values are skipped.
function Swing.OnSwing(duration, swingType)
    if IsSecret(duration) or IsSecret(swingType) or type(duration) ~= "number" or duration ~= duration
            or duration <= 0 or duration == math.huge then
        return
    end
    local row = rows[swingType]
    if not row then
        return
    end
    local before, wasResting = table.concat(ShownRows(), ","), Resting()
    activeUntil[swingType] = Now() + duration + Swing.LINGER
    Cancel(activeTimers[swingType])
    activeTimers[swingType] = NewTimer(duration + Swing.LINGER, function()
        activeTimers[swingType] = nil
        Swing.Refresh()
    end)
    if swingType == 0 then
        lastMelee = {at = Now(), duration = duration}
        Cancel(meleeTimer)
        meleeTimer = NewTimer(duration + Swing.MELEE_GRACE, Swing.Evaluate)
        Swing.Evaluate()
    elseif swingType == 1 then
        ohSeen = true
    elseif swingType == 2 then
        lastRanged = duration
        rangedReset = false
        StartHold(duration)
    end
    -- A melee swing restarts the ranged timer on Forever (WeaponSwingTimer
    -- SixxFix's finding; Dyre: "Yes, both"): the ranged bar starts over from
    -- now with the last ranged length, grey until the next shot.
    if swingType ~= 2 and lastRanged and rows[2] then
        rangedReset = true
        StartHold(lastRanged)
        StartBar(rows[2], lastRanged)
        PaintRows()
    end
    -- Grow or shrink only when the rows shown change, or the rest ends.
    if wasResting or table.concat(ShownRows(), ",") ~= before then
        Swing.Refresh()
    elseif swingType == 2 then
        PlaceHold()
        PaintRows()
    end
    StartBar(row, duration)
end

-- The cast bar ---------------------------------------------------------------------------

-- Where each event carries castBarID (UnitDocumentation.lua; never secret).
local CAST_ID_ARG = {UNIT_SPELLCAST_INTERRUPTED = 5, UNIT_SPELLCAST_CHANNEL_STOP = 5,
    UNIT_SPELLCAST_EMPOWER_STOP = 6}

local function CastBarID(event, ...)
    return (select(CAST_ID_ARG[event] or 4, ...))
end

-- UnitCastingInfo or UnitChannelInfo for the player, or nil (no cast). Values
-- may be secret: they are passed on, never compared or computed, except the
-- start and end times when they are plain (the fallback below).
local function ReadCast(channel)
    local read = rawget(_G, channel and "UnitChannelInfo" or "UnitCastingInfo")
    if type(read) ~= "function" then
        return nil
    end
    local r = {pcall(read, "player")}
    if not r[1] or r[2] == nil then
        return nil
    end
    local info = {name = r[2], text = r[3], start = r[5], finish = r[6]}
    if channel then
        info.locked, info.id = r[8], r[12]
    else
        info.locked, info.id = r[9], r[11]
    end
    return info
end

-- The client's duration object for the cast; else one built from plain start
-- and end times; else nil (no bar).
local function CastDuration(channel, info)
    local get = rawget(_G, channel and "UnitChannelDuration" or "UnitCastingDuration")
    if type(get) == "function" then
        local ok, duration = pcall(get, "player")
        if ok and duration ~= nil then
            return duration
        end
    end
    local start, finish = info.start, info.finish
    if IsSecret(start) or IsSecret(finish) or type(start) ~= "number" or type(finish) ~= "number"
            or finish <= start then
        return nil
    end
    local duration = C_DurationUtil.CreateDuration()
    duration:SetTimeFromStart(start / 1000, (finish - start) / 1000)
    return duration
end

local function TimerDirection(channel)
    local enum = type(Enum) == "table" and Enum.StatusBarTimerDirection
    if channel then
        return enum and enum.RemainingTime or 1
    end
    return enum and enum.ElapsedTime or 0
end

local function Interpolation()
    local enum = type(Enum) == "table" and Enum.StatusBarInterpolation
    return enum and enum.Immediate or 0
end

local function SetCastDuration(duration)
    widget.castBar:SetTimerDuration(duration, Interpolation(), TimerDirection(castState.channel))
    if castBinding then
        castBinding:SetDuration(duration)
        if type(castBinding.SetEnabled) == "function" then
            castBinding:SetEnabled(true)
        end
    end
end

local function LockedLook()
    if castState.locked then
        return "locked"
    end
    return castState.channel and "channel" or "cast"
end

local function ClearCast()
    Cancel(castTimer)
    castTimer = nil
    if castState == nil then
        return
    end
    castState = nil
    if castBinding and type(castBinding.SetEnabled) == "function" then
        castBinding:SetEnabled(false)
    end
    if widget then
        widget.castBar:SetMinMaxValues(0, 1)
        widget.castBar:SetValue(0)
        Swing.Refresh()
    end
end
Swing.ClearCast = ClearCast

-- A cast or channel starts (or is read at a reload or a switch turned on).
local function StartCast(channel, id)
    local info = ReadCast(channel)
    if not info then
        return
    end
    local duration = CastDuration(channel, info)
    if not duration then
        return
    end
    Cancel(castTimer)
    castTimer = nil
    -- A secret "cannot be interrupted" answer cannot be read: the plain look.
    local locked = not IsSecret(info.locked) and info.locked == true
    castState = {id = id, channel = channel, locked = locked}
    castState.look = LockedLook()
    local text = info.text
    if text == nil then
        text = info.name
    end
    SetCastName(text)
    SetCastDuration(duration)
    Swing.Refresh()
end

-- Pushback: the same cast, a new duration.
local function UpdateCast(channel)
    local info = ReadCast(channel)
    local duration = info and CastDuration(channel, info)
    if duration then
        SetCastDuration(duration)
    end
end

-- The cast ended: full and gone after a moment, or red with the game's word.
local function EndCast(failedText)
    if failedText == nil and castState.ending then
        return
    end
    if castState.ending == "failed" then
        return
    end
    Cancel(castTimer)
    castState.ending = failedText and "failed" or "done"
    if failedText then
        castState.look = "failed"
        SetCastName(failedText)
    end
    if castBinding and type(castBinding.SetEnabled) == "function" then
        castBinding:SetEnabled(false)
    end
    widget.castBar:SetMinMaxValues(0, 1)
    widget.castBar:SetValue(1)
    castTimer = NewTimer(failedText and Swing.CAST_FAIL_HOLD or Swing.CAST_DONE_HOLD, ClearCast)
    PaintCast()
end

local function GameWord(name, fallback)
    local word = rawget(_G, name)
    return type(word) == "string" and word or fallback
end

-- Only the cast shown: a press that fails while another cast runs (a
-- spammed macro) or a stop for an older cast changes nothing.
local function Matches(id)
    return castState ~= nil and castState.id == id
end

function Swing.OnCastEvent(event, ...)
    if event == "PLAYER_ENTERING_WORLD" then
        Swing.SyncCast()
        return
    end
    local unit = ...
    if not IsSecret(unit) and unit ~= "player" then
        return
    end
    if event == "UNIT_SPELLCAST_INTERRUPTIBLE" or event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
        Swing.OnInterruptible(event)
        return
    end
    local id = CastBarID(event, ...)
    if event == "UNIT_SPELLCAST_START" then
        StartCast(false, id)
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_EMPOWER_START" then
        StartCast(true, id)
    elseif not Matches(id) then
        return
    elseif event == "UNIT_SPELLCAST_DELAYED" then
        if not castState.ending then
            UpdateCast(false)
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_UPDATE" or event == "UNIT_SPELLCAST_EMPOWER_UPDATE" then
        if not castState.ending then
            UpdateCast(true)
        end
    elseif event == "UNIT_SPELLCAST_STOP" then
        EndCast(nil)
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        local interruptedBy = select(4, ...)
        local interrupted = not IsSecret(interruptedBy) and interruptedBy ~= nil
        EndCast(interrupted and GameWord("INTERRUPTED", "Interrupted") or nil)
    elseif event == "UNIT_SPELLCAST_EMPOWER_STOP" then
        local complete = select(4, ...)
        local interrupted = not IsSecret(complete) and complete == false
        EndCast(interrupted and GameWord("INTERRUPTED", "Interrupted") or nil)
    elseif event == "UNIT_SPELLCAST_FAILED" then
        EndCast(GameWord("FAILED", "Failed"))
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
        EndCast(GameWord("INTERRUPTED", "Interrupted"))
    end
end

-- The two events without castBarID: the cast shown changes color.
function Swing.OnInterruptible(event)
    if castState and not castState.ending then
        castState.locked = event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE"
        castState.look = LockedLook()
        PaintCast()
    end
end

-- A cast already running (a reload, or the switch turned on mid-cast).
function Swing.SyncCast()
    local channel = ReadCast(true)
    if channel then
        StartCast(true, channel.id)
        return
    end
    local cast = ReadCast(false)
    if cast then
        StartCast(false, cast.id)
    end
end

-- /dct probe_cast: what the client gives for your own casts (secret or not),
-- in and out of combat. Off at login; never saved.
local function Plainness(value)
    if IsSecret(value) then
        return "secret"
    end
    return value == nil and "nil" or "plain"
end

local function ProbeRead(channel)
    local read = rawget(_G, channel and "UnitChannelInfo" or "UnitCastingInfo")
    if type(read) ~= "function" then
        return "missing"
    end
    local r = {pcall(read, "player")}
    if not r[1] then
        return "error"
    end
    if r[2] == nil then
        return "none"
    end
    local locked = channel and r[8] or r[9]
    return "name=" .. Plainness(r[2]) .. " text=" .. Plainness(r[3]) .. " start=" .. Plainness(r[5]) .. " end="
        .. Plainness(r[6]) .. " lock=" .. Plainness(locked)
end

local function ProbeDuration(channel)
    local get = rawget(_G, channel and "UnitChannelDuration" or "UnitCastingDuration")
    if type(get) ~= "function" then
        return "missing"
    end
    local ok, duration = pcall(get, "player")
    if not ok then
        return "error"
    end
    return Plainness(duration)
end

local function CastSecretAnswer()
    local secrets = rawget(_G, "C_Secrets")
    local ask = type(secrets) == "table" and secrets.ShouldUnitSpellCastingBeSecret
    if type(ask) ~= "function" then
        return "missing"
    end
    local ok, answer = pcall(ask, "player")
    if not ok then
        return "error"
    end
    if IsSecret(answer) then
        return "secret"
    end
    return tostring(answer)
end

function Swing.CastProbeLog(event, ...)
    if not castProbeOn then
        return
    end
    local word = event:gsub("^UNIT_SPELLCAST_", ""):lower()
    local id = event ~= "PLAYER_ENTERING_WORLD" and CastBarID(event, ...)
    ns.Report("probe_cast " .. word .. " id=" .. (IsSecret(id) and "secret" or tostring(id))
        .. (InCombat() and " combat" or " calm") .. " secret=" .. CastSecretAnswer()
        .. " | cast " .. ProbeRead(false) .. " dur=" .. ProbeDuration(false)
        .. " | channel " .. ProbeRead(true) .. " dur=" .. ProbeDuration(true))
end

function Swing.CastProbeOn()
    return castProbeOn
end

-- Registers the cast events while the cast bar or the probe wants them.
function Swing.SetupCast()
    if not castEvents then
        return
    end
    local wanted = CastWanted()
    local listen = wanted or castProbeOn
    for _, event in ipairs(Swing.CAST_EVENTS) do
        if EventExists(event) then
            if not listen then
                castEvents:UnregisterEvent(event)
            elseif type(castEvents.RegisterUnitEvent) == "function" then
                castEvents:RegisterUnitEvent(event, "player")
            else
                castEvents:RegisterEvent(event)
            end
        end
    end
    if listen then
        castEvents:RegisterEvent("PLAYER_ENTERING_WORLD")
    else
        castEvents:UnregisterEvent("PLAYER_ENTERING_WORLD")
    end
    if not wanted then
        ClearCast()
    elseif not castWasWanted then
        Swing.SyncCast()
    end
    castWasWanted = wanted
end

function Swing.SetCastProbe(on)
    castProbeOn = on == true
    Swing.SetupCast()
    if castProbeOn then
        local util = type(C_DurationUtil) == "table" and C_DurationUtil or {}
        ns.Report("probe_cast APIs: UnitCastingDuration="
            .. tostring(type(rawget(_G, "UnitCastingDuration")) == "function")
            .. " UnitChannelDuration=" .. tostring(type(rawget(_G, "UnitChannelDuration")) == "function")
            .. " textBinding=" .. tostring(type(util.CreateDurationTextBinding) == "function")
            .. " slices=" .. tostring(widget ~= nil and widget.sliced == true)
            .. " spark=" .. tostring(widget ~= nil and widget.sparkAnchored == true)
            .. " castAtlas=" .. tostring(AtlasExists(Swing.CAST_ATLAS.cast))
            .. " gameBar=" .. tostring(type(rawget(_G, "PlayerCastingBarFrame")) == "table"))
    end
end

-- "Hide the game's cast bar": what oUF and Quartz do (UnregisterAllEvents,
-- Hide), on an unprotected frame; no field of the game's frame is written.
-- Back with no reload: the events its SetUnit registers, for unit "player",
-- only on a bar DCT hid. A change in combat waits for combat's end.
local function HideGameWanted()
    return CastWanted() and DB().hideGameCastBar == true
end

function Swing.ApplyGameCastBar()
    DTT.OutOfCombat("gameCastBar", function()
        local hide = HideGameWanted()
        for _, name in ipairs(Swing.GAME_CAST_BARS) do
            local frame = rawget(_G, name)
            if type(frame) == "table" then
                if hide and not hiddenBars[frame] then
                    -- Only a bar in use (the gamepad bar has no unit otherwise).
                    if type(frame.IsEventRegistered) == "function"
                            and frame:IsEventRegistered("UNIT_SPELLCAST_START") then
                        frame:UnregisterAllEvents()
                        frame:Hide()
                        hiddenBars[frame] = true
                    end
                elseif not hide and hiddenBars[frame] then
                    for _, event in ipairs(Swing.CAST_EVENTS) do
                        if EventExists(event) then
                            if type(frame.RegisterUnitEvent) == "function" then
                                frame:RegisterUnitEvent(event, "player")
                            else
                                frame:RegisterEvent(event)
                            end
                        end
                    end
                    frame:RegisterEvent("PLAYER_ENTERING_WORLD")
                    hiddenBars[frame] = nil
                end
            end
        end
    end)
end

function Swing.HiddenGameBars()
    local count = 0
    for _ in pairs(hiddenBars) do
        count = count + 1
    end
    return count
end

-- The frame ------------------------------------------------------------------------------

local function NewRow(swingType)
    local frame = CreateFrame("Frame", nil, widget)
    local back = frame:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(frame)
    back:SetTexture("Interface\\Buttons\\WHITE8X8")
    SetColor(back, {0, 0, 0, 0.5})
    local bar = CreateFrame("StatusBar", nil, frame)
    bar:SetAllPoints(frame)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local row = {frame = frame, bar = bar, width = Swing.WIDTH.default - 2 * PAD}
    if swingType == 2 then
        row.hold = bar:CreateTexture(nil, "OVERLAY")
        row.hold:SetTexture("Interface\\Buttons\\WHITE8X8")
        SetColor(row.hold, HOLD_COLOR)
        row.hold:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
        row.hold:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, 0)
        row.hold:Hide()
        -- The clip zones, under the red zone: Aimed Shot, then Sniper Shot over it.
        row.clips = {}
        for index, color in ipairs(CLIP_COLORS) do
            local zone = bar:CreateTexture(nil, "OVERLAY", nil, index - 3)
            zone:SetTexture("Interface\\Buttons\\WHITE8X8")
            SetColor(zone, color)
            zone:Hide()
            row.clips[index] = zone
        end
    end
    -- On its own frame above the bar, so the fill never covers it.
    local text = CreateFrame("Frame", nil, frame)
    text:SetAllPoints(frame)
    text:SetFrameLevel(bar:GetFrameLevel() + 2)
    row.label = text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.label:SetPoint("LEFT", frame, "LEFT", 4, 0)
    return row
end

-- The rounded Tactical frame: a fill and an edge, 9-sliced so the corners
-- keep their shape at any size. Where the client has no slices, the square
-- Backdrop edge stays.
local function BuildFrameArt()
    local function Slice(texture, file)
        texture:SetTexture(file)
        texture:SetAllPoints(widget.box)
        local margin = Swing.TACTICAL_SLICE
        texture:SetTextureSliceMargins(margin, margin, margin, margin)
        local mode = type(Enum) == "table" and Enum.UITextureSliceMode
        if type(texture.SetTextureSliceMode) == "function" then
            texture:SetTextureSliceMode(mode and mode.Stretched or 0)
        end
        texture:Hide()
    end
    widget.boxFill = widget.box:CreateTexture(nil, "BACKGROUND")
    widget.boxEdge = widget.box:CreateTexture(nil, "BORDER")
    widget.sliced = type(widget.boxFill.SetTextureSliceMargins) == "function"
    if widget.sliced then
        Slice(widget.boxFill, Swing.TACTICAL_TEXTURES.fill)
        Slice(widget.boxEdge, Swing.TACTICAL_TEXTURES.edge)
    else
        widget.boxFill:Hide()
        widget.boxEdge:Hide()
    end
end

-- The cast bar on the header line, its spark, the name (on the top frame,
-- above the rows' words), and the time.
local function BuildCast(top)
    local cast = CreateFrame("Frame", nil, widget)
    local back = cast:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(cast)
    back:SetTexture("Interface\\Buttons\\WHITE8X8")
    SetColor(back, {0, 0, 0, 0.5})
    local bar = CreateFrame("StatusBar", nil, cast)
    bar:SetAllPoints(cast)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    widget.cast, widget.castBar = cast, bar
    local spark = bar:CreateTexture(nil, "OVERLAY")
    if AtlasExists(Swing.CAST_SPARK_ATLAS) then
        spark:SetAtlas(Swing.CAST_SPARK_ATLAS)
    else
        spark:SetTexture(Swing.CAST_SPARK_FILE)
        spark:SetBlendMode("ADD")
    end
    spark:SetSize(8, ROW_HEIGHT + 8)
    spark:Hide()
    widget.castSpark = spark
    widget.castName = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if type(widget.castName.SetWordWrap) == "function" then
        widget.castName:SetWordWrap(false)
    end
    widget.castName:Hide()
    widget.castTime = top:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    widget.castTime:Hide()
    cast:Hide()
    -- The client updates the time text from the duration (no OnUpdate);
    -- without a binding, no time.
    local util = C_DurationUtil
    if type(util.CreateDurationTextBinding) == "function" then
        local ok, binding = pcall(util.CreateDurationTextBinding)
        if ok and binding ~= nil then
            if type(binding.SetToDefaults) == "function" then
                binding:SetToDefaults()
            end
            binding:SetFontString(widget.castTime)
            if type(binding.SetUpdateInterval) == "function" then
                binding:SetUpdateInterval(0.1)
            end
            if type(binding.SetEnabled) == "function" then
                binding:SetEnabled(false)
            end
            castBinding = binding
        end
    end
    SetCastLook("cast")
end

local function Build()
    widget = ns.toolkit.CreateWidget({
        addon = DTT.ADDON, key = "swing", title = "Swing timer", name = "DyresCombatToolsSwingTimer",
        store = DB().frame, width = Swing.WIDTH.default, height = 60,
        point = DTT.SWING_POINT,
        -- Opacity is this file's own, in and out of combat (Swing.Opacity).
        sizes = {scale = true, width = Swing.WIDTH},
        measure = function() return Measure() end,
        hint = "Swing timer · drag to move · /dyre lock when done",
        onLayout = function(_, width) Layout(width) end,
        onUnlock = function(_, unlocked)
            if unlocked then
                SampleBars()
            else
                ClearBars()
            end
            Swing.Refresh()
        end,
    })
    widget:SetFrameStrata("MEDIUM")
    widget.box = CreateFrame("Frame", nil, widget, "BackdropTemplate")
    widget.box:SetAllPoints(widget)
    widget.box:SetFrameLevel(math.max(0, widget:GetFrameLevel()))
    -- On its own frame above the box and the bars, so neither covers it.
    local top = CreateFrame("Frame", nil, widget)
    top:SetAllPoints(widget)
    top:SetFrameLevel(widget:GetFrameLevel() + 6)
    widget.header = top:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    -- A thin strip along the top takes the mouse also while locked, so a
    -- Ctrl-drag can move the frame then (the toolkit's locked-move rule needs
    -- a part that takes the mouse); the rest stays click-through.
    widget.handle = CreateFrame("Frame", nil, widget)
    widget.handle:SetFrameLevel(widget:GetFrameLevel() + 7)
    widget.handle:EnableMouse(true)
    widget:AddDragHandle(widget.handle)
    for swingType = 0, 2 do
        rows[swingType] = NewRow(swingType)
    end
    BuildFrameArt()
    BuildCast(top)
    ApplyTheme()
    Swing.Refresh()
end

function Swing.Widget()
    return widget
end

function Swing.Rows()
    return rows
end

-- The auto ranged attack timing probe, arat (Dyre named it: it logs any
-- ranged weapon, Auto Shot too; /dct probe_arat on and off, as the family's other
-- probes; Dyre, 2026-12-01: "Yes, add the probe", after a CurseForge player
-- asked for a wand "stand still" zone).
-- Nobody has checked in client when moving delays a wand shot on Forever,
-- so this logs to chat, while on, each ranged swing (and the gap since the
-- last), each start and stop of moving, the player's casts that succeed,
-- fail, or are interrupted, and auto-repeat start and stop, each with its
-- time since the last ranged swing. Off at login; never saved. Events
-- only: the cast events are registered only while it is on.
-- (Auto-repeat start and stop are always registered: the wand cue uses them.)
Swing.PROBE_EVENTS = {"UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET",
    "UNIT_SPELLCAST_INTERRUPTED"}
local probeOn, probeSwingAt = false, nil
local PROBE_WORDS = {
    UNIT_SPELLCAST_SUCCEEDED = "cast done", UNIT_SPELLCAST_FAILED = "cast failed",
    UNIT_SPELLCAST_FAILED_QUIET = "cast failed (quiet)", UNIT_SPELLCAST_INTERRUPTED = "cast interrupted",
    START_AUTOREPEAT_SPELL = "auto-repeat on", STOP_AUTOREPEAT_SPELL = "auto-repeat off",
    PLAYER_STARTED_MOVING = "move start", PLAYER_STOPPED_MOVING = "move stop",
}

local function ProbeNumber(value)
    if IsSecret(value) then
        return "secret"
    end
    return type(value) == "number" and string.format("%.2f", value) or tostring(value)
end

local function ProbeSince()
    return probeSwingAt and ("+" .. string.format("%.2f", Now() - probeSwingAt)) or "-"
end

function Swing.ProbeLog(event, ...)
    if not probeOn then
        return
    end
    if event == "PLAYER_SWING" then
        local duration, swingType = ...
        if IsSecret(swingType) or swingType ~= 2 then
            return
        end
        local now = Now()
        local gap = probeSwingAt and string.format("%.2f", now - probeSwingAt) or "-"
        probeSwingAt = now
        ns.Report("probe_arat ranged swing " .. ProbeNumber(duration) .. " s, gap " .. gap .. " s")
        return
    end
    local words = PROBE_WORDS[event]
    if not words then
        return
    end
    local line = "probe_arat " .. ProbeSince() .. " " .. words
    if event:find("^UNIT_SPELLCAST") then
        local unit, _, spellID = ...
        if unit ~= "player" then
            return
        end
        local id = (not IsSecret(spellID) and type(spellID) == "number") and string.format("%d", spellID)
        line = line .. " spell " .. (id or ProbeNumber(spellID))
    end
    ns.Report(line)
end

function Swing.ProbeOn()
    return probeOn
end

function Swing.SetProbe(on)
    probeOn, probeSwingAt = on and true or false, nil
    if events then
        for _, event in ipairs(Swing.PROBE_EVENTS) do
            if EventExists(event) then
                if not probeOn then
                    events:UnregisterEvent(event)
                elseif event:find("^UNIT_") and type(events.RegisterUnitEvent) == "function" then
                    events:RegisterUnitEvent(event, "player")
                else
                    events:RegisterEvent(event)
                end
            end
        end
    end
end

-- Events ---------------------------------------------------------------------------------

local function OnEvent(_, event, ...)
    Swing.ProbeLog(event, ...)
    if event == "PLAYER_SWING" then
        Swing.OnSwing(...)
    elseif event == "SPELL_RANGE_CHECK_UPDATE" then
        OnRangeUpdate(...)
    elseif event == "PLAYER_TARGET_CHANGED" then
        for _, probe in pairs(probes) do
            probe.inRange = nil
        end
        SetWandStopped(false)
        Swing.Evaluate()
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        inCombat = event == "PLAYER_REGEN_DISABLED"
        if not inCombat then
            wandStopped = false
        end
        if not inCombat and not Unlocked() then
            EndSwings()
        end
        Swing.Refresh()
        -- The kill that ended combat sends no range event: a dead target has
        -- no range word.
        if not inCombat then
            Swing.Evaluate()
        end
    elseif event == "START_AUTOREPEAT_SPELL" then
        SetWandStopped(false)
    elseif event == "STOP_AUTOREPEAT_SPELL" then
        OnAutoRepeatStop()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        wandStopped = false
        ohSeen, lastRanged, rangedReset = false, nil, false
        Swing.SetupProbes()
        Swing.Refresh()
        Swing.Evaluate()
    elseif event == "SPELLS_CHANGED" then
        Swing.SetupProbes()
        Swing.Evaluate()
    elseif event == "PLAYER_STARTED_MOVING" or event == "PLAYER_STOPPED_MOVING" then
        moving = event == "PLAYER_STARTED_MOVING"
        if moving then
            moveStartAt = Now()
        end
        if holding then
            PaintRows()
        end
    end
end

local EVENTS = {"PLAYER_SWING", "SPELL_RANGE_CHECK_UPDATE", "PLAYER_TARGET_CHANGED", "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "SPELLS_CHANGED", "PLAYER_STARTED_MOVING",
    "PLAYER_STOPPED_MOVING", "START_AUTOREPEAT_SPELL", "STOP_AUTOREPEAT_SPELL"}

local function CheckAPIs()
    Swing.barsAvailable = EventExists("PLAYER_SWING") and type(C_DurationUtil) == "table"
        and type(C_DurationUtil.CreateDuration) == "function"
    -- The cast bar fills the same way as the swing bars (no PLAYER_SWING, as
    -- on Classic Era: greyed there).
    Swing.castAvailable = Swing.barsAvailable and EventExists("UNIT_SPELLCAST_START")
        and (type(rawget(_G, "UnitCastingDuration")) == "function" or type(rawget(_G, "UnitCastingInfo")) == "function")
    Swing.rangeAvailable = EventExists("SPELL_RANGE_CHECK_UPDATE") and type(C_Spell) == "table"
        and type(C_Spell.EnableSpellRangeCheck) == "function"
    return Swing.barsAvailable or Swing.rangeAvailable
end

-- A setting changed, or a profile was applied.
function ns.RefreshSwing()
    if not widget then
        return
    end
    if not WandCueWanted() then
        wandStopped = false
    end
    ApplyTheme()
    Swing.SetupProbes()
    Swing.SetupCast()
    Swing.ApplyGameCastBar()
    Swing.Refresh()
    Swing.Evaluate()
end

-- From Tank.lua's InitializeTank, right after the saved settings load (so
-- also on a client without the threat API). Quiet at login.
function ns.InitializeSwing()
    if widget or not CheckAPIs() then
        return
    end
    events = CreateFrame("Frame")
    for _, event in ipairs(EVENTS) do
        if EventExists(event) then
            events:RegisterEvent(event)
        end
    end
    events:SetScript("OnEvent", OnEvent)
    inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() == true
    Build()
    if EventExists("UNIT_SPELLCAST_START") then
        castEvents = CreateFrame("Frame")
        castEvents:SetScript("OnEvent", function(_, event, ...)
            Swing.CastProbeLog(event, ...)
            if CastWanted() then
                Swing.OnCastEvent(event, ...)
            end
        end)
    end
    Swing.SetupProbes()
    Swing.SetupCast()
    Swing.ApplyGameCastBar()
    Swing.Evaluate()
end

-- Settings: a section on DCT's page, after Tank Tools ------------------------------

local category, layout
-- On another AddOn's page, each setting variable gets that page's own name
-- (Blizzard refuses a name registered twice).
local function Plain(name) return name end
local Var = Plain

local function Section(text)
    if type(CreateSettingsListSectionHeaderInitializer) == "function" and type(layout) == "table"
            and type(layout.AddInitializer) == "function" then
        layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(text))
    end
end

local function Proxy(variable, variableType, name, default, getValue, setValue)
    return Settings.RegisterProxySetting(category, Var(variable), variableType, name, default, getValue, setValue)
end

local function Checkbox(variable, name, key, default, tooltip)
    local setting = Proxy(variable, Settings.VarType.Boolean, name, default,
        function() return DB()[key] end,
        function(value)
            DB()[key] = value == true
            ns.RefreshSwing()
        end)
    return Settings.CreateCheckbox(category, setting, tooltip)
end

-- Greyed while it does not apply (never hidden), and checked again when one
-- of these settings changes (Blizzard's own initializer methods).
local function Greyed(initializer, predicate, watch)
    if type(initializer) == "table" then
        if type(initializer.AddModifyPredicate) == "function" then
            initializer:AddModifyPredicate(predicate)
        end
        if type(initializer.AddEvaluateStateCVar) == "function" then
            for _, variable in ipairs(watch) do
                initializer:AddEvaluateStateCVar(Var(variable))
            end
        end
    end
    return initializer
end

local function Dropdown(variable, name, key, choices, labels, default, tooltip)
    if type(Settings.CreateDropdown) ~= "function" or type(Settings.CreateControlTextContainer) ~= "function" then
        return
    end
    local setting = Proxy(variable, Settings.VarType.String, name, default,
        function() return DB()[key] end,
        function(value)
            DB()[key] = OneOf(value, choices, DB()[key])
            ns.RefreshSwing()
        end)
    local function Options()
        local container = Settings.CreateControlTextContainer()
        for _, choice in ipairs(choices) do
            container:Add(choice, labels[choice])
        end
        return container:GetData()
    end
    return Settings.CreateDropdown(category, setting, Options, tooltip)
end

-- A percent slider with its number at the right and the gold default mark.
local function OpacitySlider(variable, name, key, tooltip)
    local range = Swing.OPACITY
    local setting = Proxy(variable, Settings.VarType.Number, name, range.default,
        function() return DB()[key] end,
        function(value)
            DB()[key] = Swing.SanitizeOpacity(value)
            Swing.ApplyOpacity()
        end)
    local options = Settings.CreateSliderOptions(range.min, range.max, range.step)
    if type(options.SetLabelFormatter) == "function" and type(MinimalSliderWithSteppersMixin) == "table"
            and MinimalSliderWithSteppersMixin.Label then
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
            function(value) return string.format("%d%%", value) end)
    end
    ns.AddDefaultTick(Settings.CreateSlider(category, setting, options, tooltip), range)
end

-- The wand zone in seconds, with its number at the right and the gold default mark.
local function WandZoneSlider(tooltip)
    local range = Swing.WAND_ZONE
    local setting = Proxy("DYRE_SWING_WAND_ZONE", Settings.VarType.Number, "Wand: red zone (seconds)",
        range.default,
        function() return DB().wandZone end,
        function(value)
            DB().wandZone = Swing.SanitizeWandZone(value)
            ns.RefreshSwing()
        end)
    local options = Settings.CreateSliderOptions(range.min, range.max, range.step)
    if type(options.SetLabelFormatter) == "function" and type(MinimalSliderWithSteppersMixin) == "table"
            and MinimalSliderWithSteppersMixin.Label then
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
            function(value) return string.format("%.2f s", value) end)
    end
    ns.AddDefaultTick(Settings.CreateSlider(category, setting, options, tooltip), range)
end

local SWING_TITLE = "Swing Timer"

-- ctx: a host page's settings section context; nil on our own page.
function ns.AddSwingSettings(pageCategory, pageLayout, ctx)
    category, layout = pageCategory, pageLayout
    Var = ctx and ctx.variable or Plain
    if not ctx then
        Section(SWING_TITLE)
    end
    Dropdown("DYRE_SWING_SHOW", "Show", "show", Swing.SHOW_MODES, Swing.SHOW_LABELS, Swing.DEFAULT_SHOW,
        "Shows the swing timer in combat, all the time, or never.")
    OpacitySlider("DYRE_SWING_OPACITY_COMBAT", "Opacity in combat", "combatOpacity",
        "How solid the swing timer is in combat.")
    OpacitySlider("DYRE_SWING_OPACITY_IDLE", "Opacity out of combat", "idleOpacity",
        "How solid the swing timer is out of combat.")
    Checkbox("DYRE_SWING_IN_USE", "Only bars in use", "inUse", true,
        "Shows only the bars you are using, and the frame grows and shrinks to fit.")
    Checkbox("DYRE_SWING_RANGE", "Range box", "range", true,
        "Colors the box around the bars green in range and red out of range, with the range state as text.")
    Checkbox("DYRE_SWING_HOLD", "Hold still cues", "hold", true,
        "Shows when moving delays your next ranged shot, or when moving stops your wand.")
    WandZoneSlider("How much of the end of your wand's bar turns red, where moving makes your next shot late.")
    Checkbox("DYRE_SWING_CLIP", "Auto Shot: clip zones", "clip", true,
        "Hunters: colors the part of the ranged bar orange where Aimed Shot or Sniper Shot delays your next Auto Shot.")
    local function CastBarApplies()
        return CastAvailable() and DB().show ~= "off"
    end
    local function CastBarOn()
        return CastWanted()
    end
    Greyed(Checkbox("DYRE_SWING_CAST_BAR", "Cast bar", "castBar", false,
        "Shows your casts and channels as a bar at the top of the swing timer."),
        CastBarApplies, {"DYRE_SWING_SHOW"})
    Greyed(Dropdown("DYRE_SWING_CAST_TIME", "Cast time", "castTime", Swing.CAST_TIME_MODES, Swing.CAST_TIME_LABELS,
        "right", "Puts your cast time to the right of the swing timer, to the left, inside the cast bar, or nowhere."),
        CastBarOn, {"DYRE_SWING_SHOW", "DYRE_SWING_CAST_BAR"})
    Greyed(Checkbox("DYRE_SWING_HIDE_GAME_CAST_BAR", "Hide the game's cast bar", "hideGameCastBar", false,
        "Hides the game's own cast bar while the swing timer shows yours."),
        CastBarOn, {"DYRE_SWING_SHOW", "DYRE_SWING_CAST_BAR"})
    Dropdown("DYRE_SWING_THEME", "Theme", "theme", Swing.THEME_KEYS, Swing.THEME_LABELS, "gold",
        "Picks the gold and black look or the tactical black and red look.")
    -- Sections version 2 maps the size rows' variables; before it they stay on
    -- our own page, so no variable is registered twice.
    if widget and (not ctx or (tonumber(ns.toolkit.SETTINGS_SECTIONS_VERSION) or 0) >= 2) then
        ns.toolkit.AddWidgetSettings(category, layout, widget, {variable = ctx and Var or nil,
            labels = {scale = "Swing timer size (%)", width = "Swing timer width"}})
    end
    Var = Plain
end

-- The sections other Dyre's AddOns show on their own pages (Dyre's Toolkit
-- 2.17.0; for Hunter Tools Forever, Dyre, 2026-12-16): the rows read and write
-- DCT's own settings. Neither has a top switch of its own ("master"): the
-- swing timer's is its Show choice, the warning is one row. Registered as the
-- files load, before any host's PLAYER_LOGIN; built only after ours.
local SECTIONS = {
    {key = "swing", title = SWING_TITLE, build = ns.AddSwingSettings},
    {key = "petTaunt", title = "Pet Taunt Warning", build = function(...) return DTT.AddPetTauntSetting(...) end},
}

function ns.RegisterSettingsSections()
    local toolkit = ns.toolkit
    if (tonumber(toolkit.SETTINGS_SECTIONS_VERSION) or 0) < 1
            or type(toolkit.RegisterSettingsSection) ~= "function" then
        return false
    end
    for _, section in ipairs(SECTIONS) do
        toolkit.RegisterSettingsSection({addon = DTT.ADDON, key = section.key, title = section.title,
            build = function(pageCategory, pageLayout, ctx)
                if not ns.settingsReady or ctx.part == "master" then
                    return false
                end
                return section.build(pageCategory, pageLayout, ctx) ~= false
            end})
    end
    return true
end

ns.RegisterSettingsSections()

-- /dct debug_swing and /dct swing_reset ---------------------------------------------------

local function Describe(value)
    if IsSecret(value) then
        return "secret"
    end
    return tostring(value)
end

function Swing.ReportDebug()
    local db = DB()
    ns.Report("swing bars=" .. tostring(Swing.barsAvailable == true) .. " range=" .. tostring(Swing.rangeAvailable == true)
        .. " show=" .. db.show .. " rangeBox=" .. tostring(db.range) .. " hold=" .. tostring(db.hold)
        .. " wandZone=" .. tostring(db.wandZone) .. " theme="
        .. db.theme .. " class=" .. tostring(DTT.classFile))
    local names = {}
    for name in pairs(probes) do
        names[#names + 1] = name
    end
    table.sort(names)
    for _, name in ipairs(names) do
        ns.Report("swing check " .. name .. " (" .. probes[name].kind .. ") inRange=" .. Describe(probes[name].inRange))
    end
    if #names == 0 then
        ns.Report("swing checks: none")
    end
    ns.Report("swing state=" .. tostring(shown) .. " now=" .. tostring(Swing.CurrentState()) .. " deadZone="
        .. tostring(Swing.deadZone == true) .. " rangedSubclass=" .. tostring(Swing.RangedSubclass()) .. " near="
        .. tostring(Hostile() and Near()) .. " wandStopped=" .. tostring(wandStopped))
    ns.Report("swing cast available=" .. tostring(CastAvailable()) .. " bar=" .. tostring(db.castBar) .. " time="
        .. db.castTime .. " hideGame=" .. tostring(db.hideGameCastBar) .. " hidden=" .. Swing.HiddenGameBars()
        .. " casting=" .. tostring(castState ~= nil) .. " textBinding=" .. tostring(castBinding ~= nil)
        .. " spark=" .. tostring(widget ~= nil and widget.sparkAnchored == true)
        .. " rounded=" .. tostring(Swing.Rounded()))
end

function ns.HandleSwingCommand(message)
    local command = type(message) == "string" and message:match("^%s*(.-)%s*$")
    command = command and command:lower():gsub("%s+", " ")
    if command == "debug_swing" then
        Swing.ReportDebug()
        return true
    elseif command == "probe_arat" or command == "probe_arat on" or command == "probe_arat off" then
        -- on, off, or with no word a toggle (Dyre, 2026-12-01).
        local on = command == "probe_arat on" or (command == "probe_arat" and not probeOn)
        Swing.SetProbe(on)
        ns.Report(on and ("probe_arat on: shoot a training dummy and move at different points of the ranged bar."
            .. " /dct probe_arat off turns it off.") or "probe_arat off.")
        return true
    elseif command == "probe_cast" or command == "probe_cast on" or command == "probe_cast off" then
        local on = command == "probe_cast on" or (command == "probe_cast" and not castProbeOn)
        if on and not castEvents then
            ns.Report("probe_cast: this client has no cast events.")
            return true
        end
        Swing.SetCastProbe(on)
        ns.Report(on and ("probe_cast on: cast and channel a few spells, in and out of combat."
            .. " /dct probe_cast off turns it off.") or "probe_cast off.")
        return true
    elseif command == "swing_reset" then
        if widget then
            widget:ResetPosition()
        end
        ns.Report("The swing timer is back in its default place.")
        return true
    end
    return false
end
