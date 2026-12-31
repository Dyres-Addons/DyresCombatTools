-- The swing timer and range box (Swing.lua). tests/run.lua loads this file
-- with its test helpers and tests/tank.lua's client harness. These mocks test
-- the rules, not the client: the timer bar's fill, the range events'
-- boundaries, and the look are in-client checks (TESTING.md).
local test, equal, contains, fixture = ...

local NAMES = {[75] = "Auto Shot", [2974] = "Wing Clip", [14267] = "Wing Clip", [2480] = "Shoot Bow",
    [7918] = "Shoot Gun", [7919] = "Shoot Crossbow", [2764] = "Throw", [5019] = "Shoot", [19434] = "Aimed Shot",
    [1310687] = "Sniper Shot"}

-- A client with the swing APIs. options: class, known (spell IDs), subclass
-- (the ranged weapon's item subclass; nil: none), missing (events the client
-- lacks), db (saved DyresCombatToolsCharDB), near (CheckInteractDistance index 3).
local function SwingFixture(options)
    options = options or {}
    -- Show is In combat by default in DCT; a test may give its own saved data.
    local db = options.db or {swing = {show = "combat"}}
    local state = fixture({noLogin = true, class = options.class or "HUNTER", db = db,
        globals = options.globals})
    local env = state.env
    local missing = options.missing or {}
    env.C_EventUtils = {IsEventValid = function(event) return not missing[event] end}
    state.checks, state.checkCalls = {}, {}
    local getName = env.C_Spell.GetSpellName
    env.C_Spell.GetSpellName = function(id) return NAMES[id] or getName(id) end
    if not options.noRangeAPI then
        env.C_Spell.EnableSpellRangeCheck = function(name, enable)
            state.checks[name] = enable or nil
            state.checkCalls[#state.checkCalls + 1] = name .. "=" .. tostring(enable)
        end
    end
    -- options.casts: spell name -> cast time in milliseconds (or a secret).
    state.casts = options.casts or {}
    -- options.speed: the ranged weapon's tooltip Speed line (right text).
    if options.speed then
        env.C_TooltipInfo = {GetItemByID = function(item)
            state.tooltipReads = (state.tooltipReads or 0) + 1
            return {lines = {{leftText = "Ranged weapon " .. item}, {leftText = "Bow", rightText = options.speed}}}
        end}
    end
    if options.speedLabel then env.SPEED = options.speedLabel end
    env.C_Spell.GetSpellInfo = function(name)
        if state.casts[name] ~= nil then return {name = name, castTime = state.casts[name]} end
    end
    env.C_DurationUtil = {CreateDuration = function()
        local duration = {}
        function duration:SetTimeFromStart(start, seconds) self.start, self.seconds = start, seconds end
        return duration
    end}
    -- The cast APIs (Forever). state.castInfo: the cast or channel running
    -- ({name, text, start, finish (ms), locked, id, channel}); options.noCastDuration:
    -- no UnitCastingDuration (the fallback); options.noBinding: no text binding.
    if not options.noBinding then
        env.C_DurationUtil.CreateDurationTextBinding = function()
            local binding = {}
            function binding:SetToDefaults() self.defaults = true end
            function binding:SetFontString(font) self.font = font end
            function binding:SetUpdateInterval(seconds) self.interval = seconds end
            function binding:SetDuration(duration) self.duration = duration end
            function binding:SetEnabled(on) self.enabled = on end
            state.binding = binding
            return binding
        end
    end
    env.UnitCastingInfo = function()
        local c = state.castInfo
        if c and not c.channel then
            return c.name, c.text, 1, c.start, c.finish, false, "guid", c.locked, 133, c.id, 0
        end
    end
    env.UnitChannelInfo = function()
        local c = state.castInfo
        if c and c.channel then
            return c.name, c.text, 1, c.start, c.finish, false, c.locked, 10, false, 0, c.id
        end
    end
    state.durations = 0
    if not options.noCastDuration then
        env.UnitCastingDuration = function()
            state.durations = state.durations + 1
            return {kind = "cast", n = state.durations}
        end
        env.UnitChannelDuration = function()
            state.durations = state.durations + 1
            return {kind = "channel", n = state.durations}
        end
    end
    env.C_Texture = {GetAtlasInfo = function(atlas)
        if options.atlases then return {atlas = atlas} end
    end}
    -- The game's player cast bar, its events registered as its SetUnit does.
    if not options.noGameBar then
        local gameBar = env.CreateFrame("StatusBar", "PlayerCastingBarFrame")
        gameBar.events.UNIT_SPELLCAST_START = true
        gameBar.events.UNIT_SPELLCAST_STOP = true
        function gameBar:IsEventRegistered(event) return self.events[event] == true end
        function gameBar:UnregisterAllEvents() self.events, self.units = {}, {} end
        state.gameBar = gameBar
    end
    state.known = {}
    for _, id in ipairs(options.known or {}) do state.known[id] = true end
    env.IsPlayerSpell = function(id) return state.known[id] == true end
    state.subclass = options.subclass
    env.GetInventoryItemID = function(_, slot)
        if slot == 18 and state.subclass then return 1000 + state.subclass end
    end
    env.C_Item = {GetItemInfoInstant = function(item)
        return item, "Weapon", "Ranged", "INVTYPE_RANGED", 1, 2, item - 1000
    end}
    state.near = options.near
    env.CheckInteractDistance = function(unit, index)
        state.nearAsked = (state.nearAsked or 0) + 1
        equal(index, 3, "about 10 yards")
        return state.near
    end
    env.UnitIsDeadOrGhost = function() return state.dead == true end
    state.fire("ADDON_LOADED", "DyresToolkit")
    state.fire("ADDON_LOADED", "DyresCombatTools")
    state.fire("PLAYER_LOGIN")
    state.swing = state.core.swing
    state.widget = state.swing.Widget()
    function state.range(spell, inRange, checks)
        state.fire("SPELL_RANGE_CHECK_UPDATE", spell, inRange, checks ~= false)
    end
    function state.settled()
        state.advance(state.swing.SETTLE)
        return state.swing.ShownState()
    end
    function state.header()
        return state.widget.header.text
    end
    function state.border()
        local color = state.widget.box.lastSetBackdropBorderColor
        return color and table.concat({color[1], color[2], color[3]}, ",")
    end
    return state
end

local GREEN, RED = "0.15,0.9,0.25", "0.95,0.15,0.1"
local REST = "0.3,0.3,0.3"

test("swing: the range rule, case by case", function()
    local RangeState = SwingFixture().swing.RangeState
    local function near() return true end
    local function far() return false end
    equal(RangeState({hostile = false, ranged = true}), nil, "no enemy target: no state")
    equal(RangeState({hostile = true, ranged = true, melee = true, near = near}), "range", "ranged wins first")
    equal(RangeState({hostile = true, ranged = false, melee = true, meleeProbe = true, near = near}), "melee")
    equal(RangeState({hostile = true, ranged = false, melee = false, meleeProbe = true, deadZone = true,
        near = near}), "deadzone")
    equal(RangeState({hostile = true, ranged = false, melee = false, meleeProbe = true, deadZone = true,
        near = far}), "far")
    equal(RangeState({hostile = true, ranged = false, deadZone = true, near = near}), "close",
        "no melee check: the dead zone and melee together")
    equal(RangeState({hostile = true, ranged = false, deadZone = true, near = near, recentMelee = true}), "melee",
        "no melee check: melee swings landing")
    equal(RangeState({hostile = true, ranged = false, deadZone = false, near = near}), "far",
        "a wand has no dead zone")
    equal(RangeState({hostile = true, melee = false, meleeProbe = true}), "far", "no ranged check: out of melee")
    equal(RangeState({hostile = true}), nil, "no answer yet")
    local asked = 0
    RangeState({hostile = true, ranged = true, deadZone = true, near = function() asked = asked + 1 end})
    equal(asked, 0, "the near check is read only when needed")
end)

test("swing: saved settings are repaired in place, with defaults", function()
    local state = SwingFixture({db = {swing = {show = "sometimes", range = "yes", hold = false, theme = "pink",
        frame = 5}}})
    local db = state.env.DyresCombatToolsCharDB.swing
    equal(db.show, "combat", "not a choice: DCT's default, In combat")
    equal(db.range, true)
    equal(db.hold, false, "a saved choice stays")
    equal(db.theme, "gold")
    equal(type(db.frame), "table")
    local saved = {show = "always"}
    equal(state.core.SanitizeSwing(saved), saved, "the same table")
    equal(SwingFixture({db = {}}).env.DyresCombatToolsCharDB.swing.show, "combat",
        "a fresh character: In combat (Dyre, 2026-11-26: on in DCT)")
    equal(SwingFixture({db = {swing = {show = "off"}}}).env.DyresCombatToolsCharDB.swing.show, "off",
        "a saved Off stays")
    equal(SwingFixture({db = {swing = {show = "always"}}}).env.DyresCombatToolsCharDB.swing.show, "always",
        "a saved Always stays")
end)

test("swing: a Hunter with Wing Clip gets RANGE, DEAD ZONE, MELEE, and TOO FAR from the range events", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2})
    equal(state.checks["Auto Shot"], true, "Auto Shot by name")
    equal(state.checks["Wing Clip"], true)
    equal(state.checks["Shoot Bow"], nil, "a Hunter's ranged check is Auto Shot")
    state.range(75, true)
    equal(state.swing.ShownState(), nil, "a change waits to settle")
    equal(state.settled(), "range")
    equal(state.header(), "RANGE")
    equal(state.border(), GREEN)
    state.near = true
    state.range(75, false)
    equal(state.settled(), "deadzone")
    equal(state.header(), "DEAD ZONE")
    equal(state.border(), RED)
    state.range(14267, true)
    equal(state.settled(), "melee", "Wing Clip's rank 2 ID is the same check")
    equal(state.border(), GREEN)
    state.range(2974, false)
    state.near = false
    state.range(75, false)
    equal(state.settled(), "far")
    equal(state.header(), "TOO FAR")
    state.range(75, false, false)
    state.range(2974, false, false)
    equal(state.settled(), nil, "no check active (target lost): no state")
end)

test("swing: the flicker at an edge does not change the box", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2, near = true})
    state.range(75, false)
    state.range(2974, false)
    equal(state.settled(), "deadzone")
    state.range(2974, true)
    state.advance(0.05)
    state.range(2974, false)
    state.advance(0.2)
    equal(state.swing.ShownState(), "deadzone", "back in time: unchanged")
end)

test("swing: below level 12 (no Wing Clip), TOO CLOSE, and MELEE while melee swings land", function()
    local state = SwingFixture({known = {75}, subclass = 3, near = true})
    equal(state.checks["Wing Clip"], nil)
    state.range(75, false)
    equal(state.settled(), "close")
    equal(state.header(), "TOO CLOSE")
    state.fire("PLAYER_SWING", 2.0, 0)
    equal(state.settled(), "melee")
    state.advance(2.0)
    equal(state.swing.ShownState(), "melee", "still within the swing and its grace")
    state.advance(0.6)
    equal(state.settled(), "close", "no swing for a swing time and a half second")
end)

test("swing: other classes use the ranged weapon's own shoot spell; a wand has no dead zone", function()
    local warrior = SwingFixture({class = "WARRIOR", known = {7918}, subclass = 3, near = true})
    equal(warrior.checks["Shoot Gun"], true)
    equal(warrior.checks["Auto Shot"], nil)
    warrior.range(7918, false)
    equal(warrior.settled(), "close", "a gun has a dead zone; no Warrior melee check yet")
    local mage = SwingFixture({class = "MAGE", known = {5019}, subclass = 19, near = true})
    equal(mage.checks["Shoot"], true)
    mage.range(5019, false)
    equal(mage.settled(), "far", "a wand out of range is too far")
    mage.range(5019, true)
    equal(mage.settled(), "range")
    local unarmed = SwingFixture({class = "ROGUE", known = {}, subclass = nil})
    equal(next(unarmed.checks), nil, "nothing to check")
end)

test("swing: changing weapons turns the old check off and the new one on", function()
    local state = SwingFixture({class = "WARRIOR", known = {7918, 2480}, subclass = 3})
    equal(state.checks["Shoot Gun"], true)
    state.subclass = 2
    state.fire("PLAYER_EQUIPMENT_CHANGED", 18, false)
    equal(state.checks["Shoot Gun"], nil, "turned off: the client keeps a check on across /reload")
    equal(state.checks["Shoot Bow"], true)
end)

test("swing: turning the range box off turns every check off and hides the state", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2})
    state.range(75, true)
    equal(state.settled(), "range")
    state.settings.DYRE_SWING_RANGE:SetValue(false)
    equal(next(state.checks), nil, "no check left on")
    equal(state.swing.CurrentState(), nil)
    state.settings.DYRE_SWING_RANGE:SetValue(true)
    equal(state.checks["Auto Shot"], true, "back on")
end)

test("swing: a swing starts its bar from the swing event; secret or odd values are skipped", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local rows = state.swing.Rows()
    state.now = 10
    state.fire("PLAYER_SWING", 2.6, 0)
    local duration = rows[0].bar.lastSetTimerDuration[1]
    equal(duration.start, 10)
    equal(duration.seconds, 2.6)
    state.fire("PLAYER_SWING", state.secret(), 0)
    equal(rows[0].bar.lastSetTimerDuration[1], duration, "a secret duration: skipped")
    state.fire("PLAYER_SWING", -1, 0)
    state.fire("PLAYER_SWING", 0 / 0, 0)
    equal(rows[0].bar.lastSetTimerDuration[1], duration, "odd values: skipped")
    state.fire("PLAYER_SWING", 2, 7)
end)

test("swing: the off-hand row shows once the off hand swings; the ranged row with a ranged weapon", function()
    local state = SwingFixture({class = "WARRIOR", known = {}, subclass = nil, db = {swing = {inUse = false}}})
    local rows = state.swing.Rows()
    equal(rows[0].frame.shown, true)
    equal(rows[1].frame.shown, false, "no off-hand swing yet")
    equal(rows[2].frame.shown, false, "no ranged weapon")
    state.fire("PLAYER_SWING", 1.8, 1)
    equal(rows[1].frame.shown, true)
    state.subclass = 2
    state.fire("PLAYER_EQUIPMENT_CHANGED", 18, false)
    equal(rows[2].frame.shown, true)
    equal(rows[1].frame.shown, false, "equipment changed: the off hand shows again once it swings")
end)

test("swing: a Hunter's last half second of Auto Shot is the red hold-still zone", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local row = state.swing.Rows()[2]
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(row.hold.shown, true)
    equal(row.hold.lastSetWidth[1], row.width / 4, "0.5 s of 2.0 s")
    equal(row.label.text, "Ranged")
    state.advance(1.5)
    equal(row.label.text, "HOLD STILL")
    state.fire("PLAYER_STARTED_MOVING")
    equal(row.label.text, "STOP", "moving in the zone")
    state.fire("PLAYER_STOPPED_MOVING")
    equal(row.label.text, "HOLD STILL")
    state.advance(0.5)
    equal(row.label.text, "Ranged", "the shot is out")
    state.settings.DYRE_SWING_HOLD:SetValue(false)
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(row.hold.shown, false, "turned off")
    state.advance(1.6)
    equal(row.label.text, "Ranged")
end)

test("swing: clip zones for Aimed Shot and Sniper Shot, from their live cast times, before the red zone", function()
    local state = SwingFixture({known = {75, 19434, 1310687}, subclass = 2,
        casts = {["Aimed Shot"] = 2000, ["Sniper Shot"] = 1500, ["Auto Shot"] = 0}})
    local row = state.swing.Rows()[2]
    state.fire("PLAYER_SWING", 3.0, 2)
    local hold = row.width * 0.5 / 3.0
    local aimed, sniper = row.clips[1], row.clips[2]
    equal(aimed.shown, true)
    equal(aimed.lastSetWidth[1], row.width * 2 / 3, "Aimed Shot: 2 s of the 3 s swing")
    equal(aimed.points[1][4], -hold, "ends where the red zone starts")
    equal(sniper.shown, true)
    equal(sniper.lastSetWidth[1], row.width * 1.5 / 3)
    state.casts["Aimed Shot"] = 2600
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(aimed.lastSetWidth[1], row.width * 1.5 / 2.0, "a cast longer than the free part: all of it")
    state.settings.DYRE_SWING_CLIP:SetValue(false)
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(aimed.shown, false, "turned off")
    equal(sniper.shown, false)
end)

local function near(actual, expected, context)
    if type(actual) ~= "number" or math.abs(actual - expected) > 1e-9 then
        error((context and context .. ": " or "") .. "expected about " .. tostring(expected) .. ", got "
            .. tostring(actual), 2)
    end
end

test("swing: Auto Shot's cast scales with ranged haste: 0.5 x swing / the weapon's base speed", function()
    local state = SwingFixture({known = {75, 19434}, subclass = 2, speed = "Speed 3.00",
        casts = {["Aimed Shot"] = 2000}})
    local row = state.swing.Rows()[2]
    near(state.swing.HoldTime(2.4), 0.4, "a 3.00 bow swinging in 2.4 s: 0.4 s")
    state.fire("PLAYER_SWING", 2.4, 2)
    near(row.hold.lastSetWidth[1], row.width * 0.4 / 2.4)
    near(row.clips[1].lastSetWidth[1], row.width * 2 / 2.4, "Aimed Shot ends where the scaled red zone starts")
    state.advance(1.9)
    equal(row.label.text, "Ranged")
    state.advance(0.1)
    equal(row.label.text, "HOLD STILL", "at 2.0 s of 2.4")
    state.fire("PLAYER_SWING", 2.4, 2)
    equal(state.tooltipReads, 1, "the base speed is read once per weapon")
    near(SwingFixture({known = {75}, subclass = 2}).swing.HoldTime(2.4), 0.5, "no tooltip: 0.5 s")
    local french = SwingFixture({known = {75}, subclass = 2, speed = "Vitesse 2,80", speedLabel = "Vitesse"})
    near(french.swing.HoldTime(2.8), 0.5, "the game's own label and a decimal comma")
    near(french.swing.HoldTime(1.4), 0.25, "and scaled")
    near(SwingFixture({known = {75}, subclass = 2, speed = "Speed 3.00"}).swing.HoldTime(0.3), 0.05,
        "short swing: scaled")
end)

test("swing: a melee swing restarts the ranged bar, grey until the next shot", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local row = state.swing.Rows()[2]
    state.fire("PLAYER_SWING", 2.0, 2)
    local gold = row.bar.lastSetStatusBarColor[1]
    state.advance(1.0)
    state.fire("PLAYER_SWING", 3.0, 0)
    local restart = row.bar.lastSetTimerDuration[1]
    equal(restart.start, 1.0, "from the melee swing")
    equal(restart.seconds, 2.0, "with the last ranged length")
    equal(row.bar.lastSetStatusBarColor[1], 0.55, "grey")
    state.advance(1.4)
    equal(row.label.text, "Ranged", "the old hold-still time is cancelled")
    state.advance(0.1)
    equal(row.label.text, "HOLD STILL", "1.5 s after the restart")
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(row.bar.lastSetStatusBarColor[1], gold, "the next shot: the theme's color again")
    local melee = SwingFixture({class = "WARRIOR", known = {}, subclass = nil})
    melee.fire("PLAYER_SWING", 2.0, 0)
    equal(melee.swing.Rows()[2].bar.lastSetTimerDuration, nil, "no ranged swing yet: nothing to restart")
end)

test("swing: no clip zone for a shot not known, instant, or with a secret cast time", function()
    local state = SwingFixture({known = {75, 19434}, subclass = 2, casts = {["Aimed Shot"] = 0}})
    local row = state.swing.Rows()[2]
    state.fire("PLAYER_SWING", 3.0, 2)
    equal(row.clips[1].shown, false, "instant")
    equal(row.clips[2].shown, false, "Sniper Shot not known")
    state.casts["Aimed Shot"] = state.secret()
    state.fire("PLAYER_SWING", 3.0, 2)
    equal(row.clips[1].shown, false, "secret: skipped")
    local level18 = SwingFixture({known = {75}, subclass = 2, casts = {}})
    level18.fire("PLAYER_SWING", 3.0, 2)
    equal(level18.swing.Rows()[2].clips[1].shown, false, "below level 20: no Aimed Shot")
end)

-- Dyre, 2026-12-06: "Build zone now" (apancy's red zone for a spammed !Shoot).
test("swing: a wand's red zone is the last 0.5 s of its bar, not scaled, with HOLD STILL and STOP", function()
    local state = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19, speed = "Speed 2.00"})
    local row = state.swing.Rows()[2]
    near(state.swing.HoldTime(1.0), 0.5, "the weapon's speed does not scale it")
    state.fire("PLAYER_SWING", 1.0, 2)
    equal(row.hold.shown, true)
    near(row.hold.lastSetWidth[1], row.width * 0.5, "0.5 s of 1.0 s")
    state.advance(0.45)
    equal(row.label.text, "Ranged")
    state.advance(0.05)
    equal(row.label.text, "HOLD STILL")
    state.fire("PLAYER_STARTED_MOVING")
    equal(row.label.text, "STOP")
    state.fire("PLAYER_STOPPED_MOVING")
    state.advance(0.5)
    equal(row.label.text, "Ranged", "the shot is due")
    state.settings.DYRE_SWING_WAND_ZONE:SetValue(0.8)
    near(row.hold.lastSetWidth[1], row.width * 0.8, "the slider moves it at once")
    state.fire("PLAYER_SWING", 1.0, 2)
    state.advance(0.2)
    equal(row.label.text, "HOLD STILL", "0.8 s of 1.0 s")
    state.settings.DYRE_SWING_WAND_ZONE:SetValue(1.0)
    state.fire("PLAYER_SWING", 0.7, 2)
    near(row.hold.lastSetWidth[1], row.width, "never more than the bar")
    state.settings.DYRE_SWING_HOLD:SetValue(false)
    state.fire("PLAYER_SWING", 1.0, 2)
    equal(row.hold.shown, false, "the hold-still switch turns it off too")
end)

test("swing: no red zone for a bow without Auto Shot; a Hunter with a wand keeps Auto Shot's zone", function()
    local bow = SwingFixture({class = "WARRIOR", known = {}, subclass = 2})
    bow.fire("PLAYER_SWING", 1.5, 2)
    equal(bow.swing.Rows()[2].hold.shown, false)
    local hunter = SwingFixture({known = {75}, subclass = 19, db = {swing = {wandZone = 0.9}}})
    near(hunter.swing.HoldTime(2.0), 0.5, "Auto Shot's 0.5 s, not the wand zone")
end)

test("swing: the wand zone slider: 0.2 to 1.0 s on steps of 0.05, the default mark, repaired when saved", function()
    local state = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19,
        globals = {MinimalSliderWithSteppersMixin = {Label = {Right = "RIGHT"}}}, db = {swing = {wandZone = 0.73}}})
    local slider = state.sliders.DYRE_SWING_WAND_ZONE
    equal(slider.options[1], 0.2)
    equal(slider.options[2], 1.0)
    equal(slider.options[3], 0.05)
    equal(slider.options.formatter(0.5), "0.50 s")
    equal(slider.dyreDefault.default, 0.5)
    equal(state.settings.DYRE_SWING_WAND_ZONE.default, 0.5)
    local db = state.swing.DB()
    equal(db.wandZone, 0.75, "to the nearest step")
    state.settings.DYRE_SWING_WAND_ZONE:SetValue(3)
    equal(db.wandZone, 1.0, "clamped")
    state.settings.DYRE_SWING_WAND_ZONE:SetValue("x")
    equal(db.wandZone, 0.5, "a bad value: 0.5 s")
    equal(state.swing.SanitizeWandZone(0.1), 0.2)
    equal(state.swing.SanitizeWandZone(0.65), 0.65)
end)

-- Dyre's probe_arat, 2026-12-01: a move stops a wand's Shoot until pressed
-- again; Dyre: "Yes, build it" (SHOOT STOPPED).
test("swing: a wand's Shoot stopped by a move shows SHOOT STOPPED until Shoot starts again", function()
    local state = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19})
    local row = state.swing.Rows()[2]
    state.units.target = true
    state.enterCombat()
    state.fire("START_AUTOREPEAT_SPELL")
    state.fire("PLAYER_SWING", 1.48, 2)
    state.advance(0.6)
    state.fire("PLAYER_STARTED_MOVING")
    state.advance(0.07)
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), true)
    equal(state.header(), "SHOOT STOPPED")
    equal(state.border(), RED)
    equal(row.label.text, "SHOOT STOPPED")
    state.fire("PLAYER_STOPPED_MOVING")
    equal(state.header(), "SHOOT STOPPED", "stays after the move ends")
    state.fire("START_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), false, "Shoot pressed again")
    equal(row.label.text, "Ranged")
    equal(state.header() == "SHOOT STOPPED", false)
    -- The target changes, or combat ends: gone.
    state.fire("PLAYER_STARTED_MOVING")
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), true)
    state.fire("PLAYER_TARGET_CHANGED")
    equal(state.swing.WandStopped(), false, "target changed")
    state.fire("PLAYER_STARTED_MOVING")
    state.fire("STOP_AUTOREPEAT_SPELL")
    state.leaveCombat()
    equal(state.swing.WandStopped(), false, "combat ended")
end)

test("swing: no SHOOT STOPPED standing still, late after a move, out of combat, no target, off, or for Hunters", function()
    local state = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19})
    state.units.target = true
    state.enterCombat()
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), false, "standing still: a dead target or your own stop")
    state.fire("PLAYER_STARTED_MOVING")
    state.advance(0.3)
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), false, "too long after the move started")
    state.fire("PLAYER_STOPPED_MOVING")
    state.units.target = nil
    state.fire("PLAYER_STARTED_MOVING")
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), false, "no enemy target")
    state.units.target = true
    state.settings.DYRE_SWING_HOLD:SetValue(false)
    state.fire("PLAYER_STARTED_MOVING")
    state.fire("STOP_AUTOREPEAT_SPELL")
    equal(state.swing.WandStopped(), false, "the hold-still switch is off")
    local calm = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19})
    calm.units.target = true
    calm.fire("PLAYER_STARTED_MOVING")
    calm.fire("STOP_AUTOREPEAT_SPELL")
    equal(calm.swing.WandStopped(), false, "out of combat")
    local hunter = SwingFixture({known = {75}, subclass = 2})
    hunter.units.target = true
    hunter.enterCombat()
    hunter.fire("PLAYER_STARTED_MOVING")
    hunter.fire("STOP_AUTOREPEAT_SPELL")
    equal(hunter.swing.WandStopped(), false, "Auto Shot: the hold-still zone, not this")
    local bow = SwingFixture({class = "WARRIOR", known = {}, subclass = 2})
    bow.units.target = true
    bow.enterCombat()
    bow.fire("PLAYER_STARTED_MOVING")
    bow.fire("STOP_AUTOREPEAT_SPELL")
    equal(bow.swing.WandStopped(), false, "wands only")
end)

-- Dyre, 2026-12-01: "Yes, add the probe" (a CurseForge player asked for a
-- wand "stand still" zone; nobody has checked when moving delays a wand shot).
test("swing: /dct probe_arat on logs ranged swings, moves, and casts with times, only while on", function()
    local state = SwingFixture({class = "WARLOCK", known = {5019}, subclass = 19})
    local slash = state.env.SlashCmdList.DYRESCOMBATTOOLS
    local frame
    for _, candidate in ipairs(state.frames) do
        if candidate.events.PLAYER_SWING then frame = candidate end
    end
    assert(frame, "the swing event frame")
    equal(frame.events.UNIT_SPELLCAST_SUCCEEDED, nil, "off at login: no cast events")
    state.fire("PLAYER_SWING", 1.5, 2)
    equal(state.find("probe_arat ranged swing"), nil, "off: nothing logged")
    slash("probe_arat")
    contains(state.find("probe_arat on:"), "training dummy")
    equal(state.swing.ProbeOn(), true, "no word: toggles on")
    slash("probe_arat")
    equal(state.swing.ProbeOn(), false, "no word: toggles off")
    slash("probe_arat  ON")
    equal(state.swing.ProbeOn(), true, "on, any case and spacing")
    slash("probe_arat on")
    equal(state.swing.ProbeOn(), true, "on stays on")
    equal(frame.events.UNIT_SPELLCAST_SUCCEEDED, true)
    equal(frame.units.UNIT_SPELLCAST_SUCCEEDED[1], "player", "the player's casts only")
    equal(frame.events.START_AUTOREPEAT_SPELL, true)
    state.now = 10
    state.fire("PLAYER_SWING", 1.5, 2)
    contains(state.find("probe_arat ranged swing 1.50 s"), "gap - s")
    state.now = 10.4
    state.fire("PLAYER_STARTED_MOVING")
    contains(state.find("probe_arat +0.40 move start"), "move start")
    state.now = 11.2
    state.fire("PLAYER_STOPPED_MOVING")
    state.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 5019)
    equal(state.find("spell 5019.00"), nil, "spell IDs print whole")
    contains(state.find("probe_arat +1.20 cast done"), "cast done spell 5019")
    state.fire("UNIT_SPELLCAST_FAILED", "player", "guid", 5019)
    contains(state.find("cast failed spell 5019"), "probe_arat +1.20")
    state.now = 12.0
    state.fire("PLAYER_SWING", 1.5, 2)
    contains(state.find("gap 2.00 s"), "probe_arat ranged swing")
    state.fire("PLAYER_SWING", 2.0, 0)
    equal(state.count("probe_arat ranged swing"), 2, "a melee swing is not logged")
    slash("probe_arat off")
    equal(state.find("probe_arat off.") ~= nil, true)
    equal(frame.events.UNIT_SPELLCAST_SUCCEEDED, nil, "off: the cast events go")
    local before = #state.messages
    state.fire("PLAYER_SWING", 1.5, 2)
    state.fire("PLAYER_STARTED_MOVING")
    equal(#state.messages, before, "off again: nothing logged")
end)

test("swing: Show is In combat by default, Always, or Off; unlocked shows it to move, unless Off", function()
    local fresh = SwingFixture({known = {75}, subclass = 2, db = {}})
    equal(fresh.widget.shown, false, "a fresh character: hidden out of combat")
    fresh.enterCombat()
    equal(fresh.widget.shown, true, "a fresh character: shown in combat")
    local state = SwingFixture({known = {75}, subclass = 2})
    local widget = state.widget
    equal(widget.shown, false, "In combat: hidden out of combat")
    state.enterCombat()
    equal(widget.shown, true, "shown when combat starts")
    state.leaveCombat()
    equal(widget.shown, false)
    state.settings.DYRE_SWING_SHOW:SetValue("always")
    equal(widget.shown, true)
    state.settings.DYRE_SWING_SHOW:SetValue("off")
    equal(widget.shown, false)
    equal(next(state.checks), nil, "Off: no range check either")
    state.toolkit.Unlock()
    equal(widget.shown, false, "Off: never shown, also while unlocked")
    state.settings.DYRE_SWING_SHOW:SetValue("combat")
    equal(widget.shown, true, "unlocked: shown to move")
    equal(state.header(), "RANGE", "a sample state while unlocked")
    state.toolkit.Lock()
    equal(widget.shown, false)
end)

test("swing: while locked, a Ctrl-drag on the top strip moves the frame; a plain drag does not", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    state.settings.DYRE_SWING_SHOW:SetValue("always")
    local widget, handle = state.widget, state.widget.handle
    equal(handle.mouse, true, "the strip takes the mouse while locked")
    equal(widget.mouse, false, "the rest stays click-through while locked")
    handle.scripts.OnDragStart()
    equal(widget.moving, nil, "no Ctrl: no move while locked")
    state.ctrl = true
    handle.scripts.OnDragStart()
    equal(widget.moving, true, "Ctrl-drag moves it")
    handle.scripts.OnDragStop()
    equal(widget.moving, false)
end)

test("swing: the theme sets the bars and the box; the state's color wins on the box", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local rows = state.swing.Rows()
    equal(rows[0].bar.lastSetStatusBarTexture[1], "Interface\\TargetingFrame\\UI-StatusBar")
    state.settings.DYRE_SWING_THEME:SetValue("tactical")
    equal(rows[0].bar.lastSetStatusBarTexture[1], "Interface\\Buttons\\WHITE8X8")
    equal(state.border(), REST, "at rest: grey")
    state.enterCombat()
    equal(state.border(), "0.55,0.05,0.05", "no state in combat: the theme's edge")
    state.range(75, true)
    state.settled()
    equal(state.border(), GREEN)
    state.settings.DYRE_SWING_THEME:SetValue("nope")
    equal(state.env.DyresCombatToolsCharDB.swing.theme, "tactical", "not a theme: unchanged")
end)

test("swing: Classic Era (no PLAYER_SWING) keeps the range box and no bars", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2, missing = {PLAYER_SWING = true}})
    equal(state.swing.barsAvailable, false)
    equal(state.swing.rangeAvailable, true)
    for swingType = 0, 2 do
        equal(state.swing.Rows()[swingType].frame.shown, false, "row " .. swingType)
    end
    state.range(75, true)
    equal(state.settled(), "range")
end)

test("swing: a client with neither API makes no frame and says nothing", function()
    local state = SwingFixture({missing = {PLAYER_SWING = true, SPELL_RANGE_CHECK_UPDATE = true}})
    equal(state.widget, nil)
    equal(state.find("swing"), nil)
end)

test("swing: settings rows, sliders, and the debug and reset commands", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2})
    equal(state.settings.DYRE_SWING_SHOW.default, "combat")
    equal(state.settings.DYRE_SWING_SHOW.name, "Show")
    equal(state.settings.DYRE_SWING_RANGE.default, true)
    equal(state.settings.DYRE_SWING_HOLD.default, true)
    equal(state.settings.DYRE_SWING_THEME.default, "gold")
    equal(state.settings.DYRE_SWING_SHOW.labels.off, "Off (never show)")
    equal(type(state.sliders.DYRE_DYRESCOMBATTOOLS_SWING_WIDTH), "table", "a width slider")
    equal(type(state.sliders.DYRE_DYRESCOMBATTOOLS_SWING_SCALE), "table")
    equal(state.sliders.DYRE_DYRESCOMBATTOOLS_SWING_OPACITY, nil, "opacity is the swing timer's own, in and out of combat")
    equal(type(state.sliders.DYRE_SWING_OPACITY_COMBAT), "table")
    equal(type(state.sliders.DYRE_SWING_OPACITY_IDLE), "table")
    equal(state.settings.DYRE_SWING_IN_USE.default, true)
    state.env.SlashCmdList.DYRESCOMBATTOOLS("debug_swing")
    contains(state.find("swing bars=true"), "class=HUNTER")
    contains(state.find("swing check Auto Shot"), "(ranged)")
    contains(state.find("swing check Wing Clip"), "(melee)")
    state.env.SlashCmdList.DYRESCOMBATTOOLS("swing_reset")
    contains(state.find("default place"), "swing timer")
end)

local function Shown(state)
    return table.concat(state.swing.ShownRows(), ",")
end

test("swing: ranged on top for a Hunter, Mage, Warlock, or Priest; main hand first for the others", function()
    for class, order in pairs({HUNTER = "2,0,1", MAGE = "2,0,1", WARLOCK = "2,0,1", PRIEST = "2,0,1",
            WARRIOR = "0,1,2", ROGUE = "0,1,2", PALADIN = "0,1,2", DRUID = "0,1,2", SHAMAN = "0,1,2"}) do
        local state = SwingFixture({class = class, known = {}, subclass = 2, db = {swing = {inUse = false}}})
        equal(table.concat(state.swing.RowOrder(), ","), order, class)
        state.fire("PLAYER_SWING", 1.5, 1)
        equal(Shown(state), order, class .. ": every row, in order")
    end
end)

test("swing: only bars in use; a Hunter shooting sees the ranged bar, and in melee the main hand joins", function()
    local state = SwingFixture({known = {75, 2974}, subclass = 2})
    local widget = state.widget
    equal(Shown(state), "2", "nothing in use: the ranged bar stays for a Hunter with a bow")
    local small = widget.height
    state.fire("PLAYER_SWING", 2.0, 2)
    equal(Shown(state), "2")
    state.fire("PLAYER_SWING", 3.0, 0)
    equal(Shown(state), "2,0", "a melee swing: the main hand joins, under the ranged bar")
    equal(widget.height > small, true, "the frame grew")
    state.advance(2.0 + state.swing.LINGER)
    equal(Shown(state), "2,0", "the melee swing is still in use")
    state.advance(1.1)
    equal(Shown(state), "2", "the melee swing ended: the main hand hides")
    equal(widget.height, small, "the frame shrank back")
    state.range(2974, true)
    state.settled()
    equal(Shown(state), "2,0", "in melee range: the main hand shows")
    state.range(2974, false)
    state.near = false
    state.range(75, false)
    state.settled()
    state.advance(10)
    equal(Shown(state), "2")
end)

test("swing: only bars in use; a Warrior keeps the main hand, the others join while in use", function()
    local state = SwingFixture({class = "WARRIOR", known = {7918}, subclass = 3})
    equal(Shown(state), "0", "the main hand stays")
    state.fire("PLAYER_SWING", 2.5, 2)
    equal(Shown(state), "0,2", "shooting: the ranged bar joins the main hand")
    state.advance(2.5 + state.swing.LINGER + 0.1)
    equal(Shown(state), "0")
    state.fire("PLAYER_SWING", 2.0, 0)
    state.fire("PLAYER_SWING", 1.8, 1)
    equal(Shown(state), "0,1", "dual wielding: both hands")
    state.toolkit.Unlock()
    equal(Shown(state), "0,1,2", "unlocked: every row, to place it")
end)

test("swing: opacity in combat and out of combat; full while unlocked", function()
    local state = SwingFixture({known = {75}, subclass = 2, db = {swing = {show = "always", combatOpacity = 90,
        idleOpacity = 42}}})
    equal(state.env.DyresCombatToolsCharDB.swing.idleOpacity, 40, "on steps of 5")
    equal(state.widget.alpha, 0.4, "out of combat")
    state.enterCombat()
    equal(state.widget.alpha, 0.9, "in combat")
    state.leaveCombat()
    state.settings.DYRE_SWING_OPACITY_IDLE:SetValue(70)
    equal(state.widget.alpha, 0.7, "at once")
    state.toolkit.Unlock()
    equal(state.widget.alpha, 1, "unlocked: solid")
    equal(state.core.swing.SanitizeOpacity(500), 100)
    equal(state.core.swing.SanitizeOpacity("x"), 100)
    equal(state.core.swing.SanitizeOpacity(3), 10)
end)

test("swing: a profile applied reads the swing settings again", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local db = state.env.DyresCombatToolsCharDB
    db.swing.show = "always"
    state.ns.ApplyProfile()
    equal(state.widget.shown, true)
end)

-- The cast bar (Dyre, 2026-12-06: "have our own drawn correctly as part of
-- the swing timer"; then "Build it"). A Mage with a wand: the Ranged row is
-- first, so the name sits on it.
local function CastFixture(options)
    options = options or {}
    options.class = options.class or "MAGE"
    options.known = options.known or {5019}
    if options.subclass == nil then options.subclass = 19 end
    options.db = options.db or {swing = {show = "always", castBar = true}}
    return SwingFixture(options)
end

local function StartCast(state, id, info)
    state.castInfo = info or {name = "Arcane Wrath", text = "Arcane Wrath", start = 1000, finish = 2500}
    state.castInfo.id = id
    state.fire(state.castInfo.channel and "UNIT_SPELLCAST_CHANNEL_START" or "UNIT_SPELLCAST_START", "player",
        "guid", 133, id)
end

test("cast bar: off by default; saved settings are repaired", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local db = state.env.DyresCombatToolsCharDB.swing
    equal(db.castBar, false, "off by default: nothing changes for current players")
    equal(db.castTime, "right")
    equal(db.hideGameCastBar, false)
    equal(state.widget.cast.shown, false)
    StartCast(state, 1)
    equal(state.widget.cast.shown, false, "off: no cast bar")
    equal(state.gameBar.events.UNIT_SPELLCAST_START, true, "off: the game's bar is untouched")
    local repaired = SwingFixture({db = {swing = {castBar = "yes", castTime = "top", hideGameCastBar = 1}}})
    local saved = repaired.env.DyresCombatToolsCharDB.swing
    equal(saved.castBar, false)
    equal(saved.castTime, "right")
    equal(saved.hideGameCastBar, false)
end)

test("cast bar: on the header line; the name on the first swing row; nothing moves", function()
    local state = CastFixture()
    state.enterCombat()
    local widget, rows = state.widget, state.swing.Rows()
    equal(state.swing.CastRow(), 2, "a Mage with a wand: Ranged first")
    local height = widget.height
    equal(widget.header.shown, true, "the header line, with the range word")
    equal(widget.cast.shown, false, "no cast: no bar")
    StartCast(state, 7)
    equal(widget.cast.shown, true)
    equal(widget.header.shown, false, "the bar covers the range word during the cast")
    equal(widget.height, height, "the same height: nothing moves")
    local point = widget.cast.points[1]
    equal(point[1] .. "," .. point[4] .. "," .. point[5], "TOPLEFT,6,-7", "centered on the header line")
    equal(widget.cast.width, rows[2].width, "the swing bars' width")
    local timer = widget.castBar.lastSetTimerDuration
    equal(timer[1].kind, "cast", "the client's duration object")
    equal(timer[3], 0, "a cast fills (ElapsedTime)")
    equal(widget.castName.text, "Arcane Wrath")
    equal(widget.castName.shown, true)
    equal(widget.castName.points[1][2], rows[2].frame, "on the Ranged row")
    equal(rows[2].label.shown, false, "the row's plain word gives way")
    equal(state.binding.duration, timer[1], "the time follows the same duration")
    equal(state.binding.enabled, true)
    equal(state.binding.font, widget.castTime)
    equal(widget.castTime.shown, true)
    local time = widget.castTime.points[1]
    equal(time[1] .. "," .. time[3] .. "," .. time[4], "LEFT,RIGHT,16", "outside the box, on the right")
    equal(widget.castSpark.shown, true, "the spark rides the fill")
    equal(widget.castSpark.points[1][2], widget.castBar.fill)
    state.fire("UNIT_SPELLCAST_STOP", "player", "guid", 133, 7)
    equal(widget.castBar.lastSetValue[1], 1, "done: full")
    equal(widget.castTime.shown, false)
    equal(state.binding.enabled, false)
    state.advance(0.3)
    equal(widget.cast.shown, false, "gone after a moment")
    equal(widget.header.shown, true, "the range word is back")
    equal(rows[2].label.shown, true)
    equal(rows[2].label.text, "Ranged")
    equal(widget.height, height)
end)

test("swing at rest: only the bar; no zones, no empty line, a grey Tactical edge", function()
    local state = SwingFixture({known = {75, 19434}, subclass = 2, casts = {["Aimed Shot"] = 2000},
        db = {swing = {show = "always", theme = "tactical"}}})
    local widget, row = state.widget, state.swing.Rows()[2]
    local resting = widget.height
    equal(state.swing.Resting(), true)
    equal(state.border(), REST)
    equal(widget.header.shown, false, "no empty line")
    equal(row.frame.points[1][5], -6, "the bar at the top of the box")
    state.enterCombat()
    equal(widget.height, resting + 17, "combat: the range line is back")
    equal(state.border(), "0.55,0.05,0.05", "combat: the theme's edge")
    state.fire("PLAYER_SWING", 3.0, 2)
    equal(row.hold.shown, true)
    equal(row.clips[1].shown, true)
    state.leaveCombat()
    equal(state.swing.Resting(), true, "at once when combat ends")
    equal(row.hold.shown, false, "no red zone on an empty bar")
    equal(row.clips[1].shown, false, "no orange zone either")
    equal(widget.height, resting)
    state.advance(2.6)
    equal(row.label.text, "Ranged", "no late HOLD STILL after combat")
    state.enterCombat()
    equal(row.hold.shown, true, "the next fight shows the last shot's zones, as before")
end)

test("swing at rest: an enemy target or a shot before combat ends it", function()
    local state = SwingFixture({known = {75}, subclass = 2, db = {swing = {show = "always"}}})
    local widget, row = state.widget, state.swing.Rows()[2]
    local resting = widget.height
    state.range(75, true)
    state.settled()
    equal(widget.height, resting + 17, "a range word: its line shows")
    equal(widget.header.text, "RANGE")
    equal(row.hold.shown, false, "no shot yet: no zone")
    local shot = SwingFixture({known = {75}, subclass = 2, db = {swing = {show = "always", range = true}}})
    shot.fire("PLAYER_SWING", 2.0, 2)
    equal(shot.swing.Resting(), false, "the opening shot")
    equal(shot.widget.height, resting + 17)
    equal(shot.swing.Rows()[2].hold.shown, true)
    shot.advance(4.1)
    equal(shot.swing.Resting(), true, "two seconds after the shot's bar")
    equal(shot.swing.Rows()[2].hold.shown, false)
    equal(shot.widget.height, resting)
end)

test("swing at rest: a killed target's range word goes when combat ends", function()
    local state = SwingFixture({known = {75}, subclass = 2, db = {swing = {show = "always"}}})
    state.enterCombat()
    state.range(75, true)
    equal(state.settled(), "range")
    state.dead = true
    state.leaveCombat()
    equal(state.settled(), nil)
    equal(state.swing.Resting(), true)
    equal(state.widget.header.shown, false)
end)

test("cast bar at rest: a cast takes the bar's place and the box keeps its size", function()
    local state = CastFixture()
    local widget, row = state.widget, state.swing.Rows()[2]
    local resting = widget.height
    StartCast(state, 7)
    equal(widget.height, resting)
    equal(widget.cast.shown, true)
    equal(row.frame.shown, false, "the empty bar gives way")
    equal(widget.cast.points[1][4] .. "," .. widget.cast.points[1][5], "6,-6")
    equal(widget.castName.shown, true)
    equal(widget.castName.lastSetWidth[1], row.width)
    state.settings.DYRE_SWING_CAST_TIME:SetValue("inside")
    equal(widget.castName.lastSetWidth[1], row.width - 72, "room for the time on the same line")
    state.enterCombat()
    equal(widget.height, resting + 17, "combat starts during the cast: the full box")
    equal(row.frame.shown, true)
    equal(widget.cast.points[1][5], -7, "the cast bar on its own line")
    equal(widget.castName.lastSetWidth[1], row.width)
    state.leaveCombat()
    state.fire("UNIT_SPELLCAST_STOP", "player", "guid", 133, 7)
    state.advance(0.3)
    equal(row.frame.shown, true, "the bar is back")
    equal(widget.height, resting)
end)

test("cast bar: the header line stays while it is on, also with the range box off", function()
    local state = CastFixture({db = {swing = {show = "always", castBar = true, range = false}}})
    state.enterCombat()
    local withBar = state.widget.height
    state.settings.DYRE_SWING_CAST_BAR:SetValue(false)
    equal(state.widget.height < withBar, true, "no range box and no cast bar: no header line")
    state.settings.DYRE_SWING_CAST_BAR:SetValue(true)
    equal(state.widget.height, withBar)
    StartCast(state, 3)
    equal(state.widget.height, withBar, "a cast does not grow the box")
end)

test("cast bar: channels drain in green; pushback sets the duration again; an interrupt shows red", function()
    local state = CastFixture({db = {swing = {show = "always", castBar = true, theme = "tactical"}}})
    local bar = state.widget.castBar
    StartCast(state, 9, {name = "Arcane Missiles", text = "Channeling", start = 1000, finish = 4000,
        channel = true})
    equal(bar.lastSetTimerDuration[1].kind, "channel")
    equal(bar.lastSetTimerDuration[3], 1, "a channel drains (RemainingTime)")
    equal(state.widget.castName.text, "Channeling", "the game's own text")
    equal(table.concat(bar.lastSetStatusBarColor, ",", 1, 3), "0,1,0", "green, as the game's channel")
    equal(bar.lastSetStatusBarTexture[1], "Interface\\Buttons\\WHITE8X8", "Tactical: its flat texture")
    local first = bar.lastSetTimerDuration[1]
    state.fire("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", "guid", 10, 9)
    equal(bar.lastSetTimerDuration[1] ~= first, true, "pushback: a new duration")
    equal(state.binding.duration, bar.lastSetTimerDuration[1])
    state.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "guid", 10, "Player-1-2", 9)
    equal(state.widget.castName.text, "Interrupted")
    equal(table.concat(bar.lastSetStatusBarColor, ",", 1, 3), "1,0,0", "red")
    state.advance(0.5)
    equal(state.widget.cast.shown, true, "red for a second")
    state.advance(0.5)
    equal(state.widget.cast.shown, false)
    StartCast(state, 10, {name = "Arcane Missiles", text = "Channeling", start = 1000, finish = 4000,
        channel = true})
    state.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "guid", 10, nil, 10)
    equal(state.widget.castName.text, "Channeling", "a channel that runs out: not red")
end)

test("cast bar: the game's colors; the Gold theme uses the game's art when the client has it", function()
    local state = CastFixture()
    local bar = state.widget.castBar
    StartCast(state, 1)
    equal(table.concat(bar.lastSetStatusBarColor, ",", 1, 3), "1,0.7,0", "yellow cast")
    equal(bar.lastSetStatusBarTexture[1], "Interface\\TargetingFrame\\UI-StatusBar")
    state.fire("UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "player")
    equal(table.concat(bar.lastSetStatusBarColor, ",", 1, 3), "0.7,0.7,0.7", "grey: cannot be interrupted")
    state.fire("UNIT_SPELLCAST_INTERRUPTIBLE", "player")
    equal(table.concat(bar.lastSetStatusBarColor, ",", 1, 3), "1,0.7,0")
    local art = CastFixture({atlases = true})
    StartCast(art, 1)
    equal(art.widget.castBar.lastSetStatusBarTexture[1], "ui-castingbar-filling-standard")
    equal(table.concat(art.widget.castBar.lastSetStatusBarColor, ",", 1, 3), "1,1,1")
    equal(art.widget.castSpark.lastSetAtlas[1], "ui-castingbar-pip")
end)

test("cast bar: only the cast shown; spammed presses and old stops change nothing", function()
    local state = CastFixture()
    StartCast(state, 20)
    state.fire("UNIT_SPELLCAST_FAILED", "player", "guid", 5019, 21)
    equal(state.widget.castName.text, "Arcane Wrath", "a failed press of another cast: no change")
    StartCast(state, 22, {name = "Frostbolt", text = "Frostbolt", start = 2000, finish = 4000})
    state.fire("UNIT_SPELLCAST_STOP", "player", "guid", 133, 20)
    equal(state.widget.castBar.lastSetValue[1], 0, "a stop for the older cast: ignored (not full)")
    equal(state.widget.castName.text, "Frostbolt")
    state.fire("UNIT_SPELLCAST_FAILED", "player", "guid", 116, 22)
    equal(state.widget.castName.text, "Failed", "the cast shown failed: red with the game's word")
    state.fire("UNIT_SPELLCAST_STOP", "player", "guid", 116, 22)
    equal(state.widget.castName.text, "Failed", "a stop after a failure stays red")
    state.advance(1)
    equal(state.widget.cast.shown, false)
    state.fire("UNIT_SPELLCAST_FAILED", "player", "guid", 5019, 23)
    equal(state.widget.cast.shown, false, "a failed press with no cast: nothing")
end)

test("cast bar: a red cue word on the row under the bar wins over the name", function()
    local state = CastFixture({db = {swing = {show = "always", castBar = true, wandZone = 0.5}}})
    local row = state.swing.Rows()[2]
    state.fire("PLAYER_SWING", 1.5, 2)
    StartCast(state, 4)
    equal(row.label.shown, false)
    equal(state.widget.castName.shown, true)
    state.advance(1.0)
    equal(row.label.text, "HOLD STILL")
    equal(row.label.shown, true, "the cue shows")
    equal(state.widget.castName.shown, false, "the name gives way")
    state.advance(0.5)
    equal(row.label.text, "Ranged")
    equal(row.label.shown, false, "the cue ended mid-cast: the name is back")
    equal(state.widget.castName.shown, true)
end)

test("cast bar: a Warrior's name sits on the main hand row", function()
    local state = CastFixture({class = "WARRIOR", known = {7918}, subclass = 3})
    equal(state.swing.CastRow(), 0)
    StartCast(state, 1)
    equal(state.swing.Rows()[0].label.shown, false)
end)

test("cast bar: secret values are passed on, never read", function()
    local state = CastFixture()
    local name, start, finish, locked = state.secret(), state.secret(), state.secret(), state.secret()
    StartCast(state, 5, {name = name, text = name, start = start, finish = finish, locked = locked})
    equal(state.widget.castName.secretText, true, "a secret name: shown through SetFormattedText")
    equal(table.concat(state.widget.castBar.lastSetStatusBarColor, ",", 1, 3), "1,0.7,0",
        "a secret 'cannot be interrupted': the plain look")
    equal(state.widget.castBar.lastSetTimerDuration[1].kind, "cast")
end)

test("cast bar: without UnitCastingDuration, a duration from plain times only", function()
    local state = CastFixture({noCastDuration = true})
    StartCast(state, 1, {name = "Fireball", text = "Fireball", start = 1000, finish = 3500})
    local duration = state.widget.castBar.lastSetTimerDuration[1]
    equal(duration.start .. "," .. duration.seconds, "1,2.5")
    local secret = CastFixture({noCastDuration = true})
    StartCast(secret, 1, {name = "Fireball", text = "Fireball", start = secret.secret(), finish = secret.secret()})
    equal(secret.widget.castBar.lastSetTimerDuration, nil, "secret times: no bar")
    equal(secret.widget.cast.shown, false)
end)

test("cast bar: a cast running at a reload or when turned on shows at once", function()
    local state = CastFixture({db = {swing = {show = "always"}}})
    state.castInfo = {name = "Evocation", text = "Channeling", start = 0, finish = 8000, channel = true, id = 3}
    state.settings.DYRE_SWING_CAST_BAR:SetValue(true)
    equal(state.widget.cast.shown, true)
    equal(state.widget.castBar.lastSetTimerDuration[3], 1)
    state.fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "guid", 12051, nil, 3)
    state.advance(0.3)
    equal(state.widget.cast.shown, false, "its castBarID matches")
end)

test("cast bar: In combat mode, the swing timer shows while you cast out of combat", function()
    local state = CastFixture({db = {swing = {show = "combat", castBar = true}}})
    equal(state.widget.shown, false)
    StartCast(state, 1)
    equal(state.widget.shown, true, "a cast before the pull shows")
    state.fire("UNIT_SPELLCAST_STOP", "player", "guid", 133, 1)
    state.advance(0.3)
    equal(state.widget.shown, false)
end)

test("cast bar: the time right, left, inside, or off", function()
    local state = CastFixture()
    local time = state.widget.castTime
    state.settings.DYRE_SWING_CAST_TIME:SetValue("left")
    equal(time.points[1][1] .. "," .. time.points[1][3] .. "," .. time.points[1][4], "RIGHT,LEFT,-16")
    state.settings.DYRE_SWING_CAST_TIME:SetValue("inside")
    equal(time.points[1][1] .. "," .. time.points[1][3] .. "," .. time.points[1][4], "RIGHT,RIGHT,-3")
    state.settings.DYRE_SWING_CAST_TIME:SetValue("off")
    StartCast(state, 1)
    equal(time.shown, false)
    local plain = CastFixture({noBinding = true})
    StartCast(plain, 1)
    equal(plain.widget.castTime.shown, false, "no text binding: no time (no OnUpdate)")
    equal(plain.widget.cast.shown, true)
end)

test("cast bar: unlocked shows a sample to place it", function()
    local state = CastFixture({db = {swing = {show = "combat", castBar = true}}})
    state.toolkit.Unlock()
    equal(state.widget.cast.shown, true)
    equal(state.widget.castName.text, "Cast bar")
    equal(state.widget.castTime.text, "1.5 s")
    equal(state.widget.castTime.shown, true)
    state.toolkit.Lock()
    equal(state.widget.cast.shown, false)
end)

test("cast bar: hide the game's cast bar, and give it back with no reload", function()
    local state = CastFixture()
    local game = state.gameBar
    state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(true)
    equal(game.shown, false)
    equal(next(game.events), nil, "its events are off (UnregisterAllEvents)")
    equal(state.swing.HiddenGameBars(), 1)
    state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(false)
    equal(game.events.UNIT_SPELLCAST_START, true, "back, from the next cast")
    equal(game.units.UNIT_SPELLCAST_START[1], "player")
    equal(game.events.UNIT_SPELLCAST_CHANNEL_STOP, true)
    equal(game.events.PLAYER_ENTERING_WORLD, true)
    equal(state.swing.HiddenGameBars(), 0)
    state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(true)
    state.settings.DYRE_SWING_CAST_BAR:SetValue(false)
    equal(game.events.UNIT_SPELLCAST_START, true, "the cast bar off gives it back")
    state.settings.DYRE_SWING_CAST_BAR:SetValue(true)
    equal(game.shown, false)
    state.settings.DYRE_SWING_SHOW:SetValue("off")
    equal(game.events.UNIT_SPELLCAST_START, true, "Show Off gives it back")
end)

test("cast bar: a change in combat waits; a bar another AddOn hid is never turned back on", function()
    local state = CastFixture()
    state.enterCombat()
    state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(true)
    equal(state.gameBar.events.UNIT_SPELLCAST_START, true, "in combat: waits")
    state.leaveCombat()
    equal(state.gameBar.events.UNIT_SPELLCAST_START, nil, "at combat's end")
    local other = CastFixture()
    other.gameBar:UnregisterAllEvents()
    other.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(true)
    other.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(false)
    equal(other.gameBar.events.UNIT_SPELLCAST_START, nil, "not hidden by DCT: left alone")
end)

test("cast bar: settings rows, greyed (never hidden) where they do not apply", function()
    local state = CastFixture({db = {swing = {show = "always"}}})
    local function Enabled(variable)
        for _, predicate in ipairs(state.settings[variable].initializer.predicates) do
            if not predicate() then return false end
        end
        return true
    end
    equal(state.settings.DYRE_SWING_CAST_BAR.default, false)
    equal(state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR.default, false)
    equal(state.settings.DYRE_SWING_CAST_TIME.default, "right")
    equal(state.settings.DYRE_SWING_CAST_TIME.labels.right, "Right of the swing timer")
    equal(Enabled("DYRE_SWING_CAST_BAR"), true)
    equal(Enabled("DYRE_SWING_CAST_TIME"), false, "greyed while the cast bar is off")
    equal(Enabled("DYRE_SWING_HIDE_GAME_CAST_BAR"), false)
    contains(table.concat(state.settings.DYRE_SWING_HIDE_GAME_CAST_BAR.initializer.watched, ","),
        "DYRE_SWING_CAST_BAR")
    state.settings.DYRE_SWING_CAST_BAR:SetValue(true)
    equal(Enabled("DYRE_SWING_CAST_TIME"), true)
    equal(Enabled("DYRE_SWING_HIDE_GAME_CAST_BAR"), true)
    state.settings.DYRE_SWING_SHOW:SetValue("off")
    equal(Enabled("DYRE_SWING_CAST_BAR"), false, "Show Off: greyed")
    local era = CastFixture({missing = {PLAYER_SWING = true}})
    equal(era.swing.castAvailable, false)
    equal(type(era.settings.DYRE_SWING_CAST_BAR), "table", "Classic Era: the row is there")
    local eraPredicates = era.settings.DYRE_SWING_CAST_BAR.initializer.predicates
    equal(eraPredicates[1](), false, "and greyed")
    era.settings.DYRE_SWING_HIDE_GAME_CAST_BAR:SetValue(true)
    equal(era.gameBar.events.UNIT_SPELLCAST_START, true, "the game's bar is never touched there")
    StartCast(era, 1)
    equal(era.widget.cast.shown, false)
end)

test("cast bar: /dct probe_cast says what the client gives, only while on", function()
    local state = CastFixture({db = {swing = {show = "always"}}})
    local slash = state.env.SlashCmdList.DYRESCOMBATTOOLS
    StartCast(state, 2)
    equal(state.find("probe_cast"), nil, "off at login")
    slash("probe_cast on")
    contains(state.find("probe_cast APIs"), "UnitCastingDuration=true")
    contains(state.find("probe_cast APIs"), "textBinding=true")
    StartCast(state, 3, {name = state.secret(), text = "Fireball", start = 1, finish = 2})
    local line = state.find("probe_cast start")
    contains(line, "id=3")
    contains(line, "calm")
    contains(line, "cast name=secret text=plain start=plain end=plain lock=nil")
    contains(line, "dur=plain")
    equal(state.widget.cast.shown, false, "the probe alone shows no bar")
    slash("probe_cast off")
    contains(state.find("probe_cast off"), "off")
    local before = state.count("probe_cast start")
    StartCast(state, 4)
    equal(state.count("probe_cast start"), before)
end)

test("rounded Tactical frame: 9-slices in the theme's colors; Gold keeps its Backdrop", function()
    local state = CastFixture({db = {swing = {show = "always", theme = "tactical"}}})
    local widget = state.widget
    equal(widget.boxFill.shown, true)
    equal(widget.boxEdge.shown, true)
    equal(widget.boxFill.texture, "Interface\\AddOns\\DyresCombatTools\\Textures\\TacticalFill")
    equal(widget.boxEdge.texture, "Interface\\AddOns\\DyresCombatTools\\Textures\\TacticalEdge")
    equal(table.concat(widget.boxEdge.lastSetTextureSliceMargins, ","), "8,8,8,8")
    equal(widget.box.lastClearBackdrop ~= nil, true, "no square Backdrop under it")
    equal(table.concat(widget.boxEdge.vertexColor, ","), REST, "at rest: grey")
    state.enterCombat()
    equal(table.concat(widget.boxEdge.vertexColor, ","), "0.55,0.05,0.05", "the theme's edge")
    state.leaveCombat()
    equal(table.concat(widget.boxFill.vertexColor, ","), "0.03,0.03,0.03")
    state.range(5019, true)
    state.settled()
    equal(table.concat(widget.boxEdge.vertexColor, ","), GREEN, "in range: green")
    state.settings.DYRE_SWING_THEME:SetValue("gold")
    equal(widget.boxFill.shown, false)
    equal(widget.boxEdge.shown, false)
    equal(widget.box.lastSetBackdrop[1].edgeFile, "Interface\\Tooltips\\UI-Tooltip-Border")
    equal(state.swing.Rounded(), false)
end)

-- Default places (Dyre, 2026-12-08: "make these the defaults for new
-- players"): the swing timer under the character, the tank bar at the top.
-- The Toolkit saves a place on a drag and when a widget's content size
-- changes (Layout.lua MoveTo), so the save rules are tested on SanitizeDB.
local function Point(point)
    return table.concat({point.point, point.relativePoint, point.x, point.y}, ",")
end

test("default places: a new character gets the swing timer under the character and the tank bar at the top", function()
    local state = SwingFixture({db = nil, known = {75}, subclass = 2})
    equal(Point(state.widget.dyre.point), "TOP,CENTER,0,-185", "its top edge 185 below the center")
    local bar = state.env.DyresToolkitTankBar
    equal(Point(bar.dyre.point), "CENTER,TOP,-4,-29", "from the top: on screen on any UI size")
    local SanitizeDB = state.ns.SanitizeDB
    local fresh = SanitizeDB(nil)
    equal(fresh.placeDefaults, 1)
    equal(fresh.swing.frame.position, nil, "no place saved: the new default applies")
    equal(fresh.bar.position, nil)
    local imported = SanitizeDB({toolkitImported = true})
    equal(imported.bar.position, nil, "a new character with nothing from Dyre's Toolkit: the new places")
    equal(SanitizeDB({}).bar.position, nil, "the profile's Defaults: the new places")
end)

test("default places: an existing save with no place keeps the old default, written once", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local SanitizeDB = state.ns.SanitizeDB
    local old = SanitizeDB({placeSaves = 1, swing = {show = "combat"}, bar = {scale = 100}})
    equal(Point(old.swing.frame.position), "CENTER,CENTER,0,-160", "the swing timer stays where it was")
    equal(Point(old.bar.position), "CENTER,CENTER,0,-180", "the tank bar stays where it was")
    equal(old.placeDefaults, 1)
    old.swing.frame.position = nil
    equal(SanitizeDB(old).swing.frame.position, nil, "written once only: the marker is there")
    local toolkit = SanitizeDB({toolkitImported = true, bar = {scale = 100}, swing = {show = "always"}})
    equal(Point(toolkit.bar.position), "CENTER,CENTER,0,-180", "copied from Dyre's Toolkit: the old places")
    equal(Point(toolkit.swing.frame.position), "CENTER,CENTER,0,-160")
end)

test("default places: an existing save with a place keeps it; Reset position gives the new place", function()
    local state = SwingFixture({known = {75}, subclass = 2})
    local dragged = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 1066.67, y = 394.5, anchor = "TOP",
        width = 220, height = 41}
    local bar = {point = "CENTER", relativePoint = "BOTTOMLEFT", x = 1062.78, y = 1170.56}
    local kept = state.ns.SanitizeDB({placeSaves = 1, swing = {frame = {position = dragged}},
        bar = {position = bar}})
    equal(kept.swing.frame.position, dragged, "kept as it was")
    equal(kept.bar.position, bar)
    state.env.SlashCmdList.DYRESCOMBATTOOLS("swing_reset")
    equal(state.env.DyresCombatToolsCharDB.swing.frame.position, nil, "reset: no place saved")
    local last = state.widget.points[#state.widget.points]
    equal(table.concat({last[1], last[3], last[4], last[5]}, ","), "TOP,CENTER,0,-185", "the new default place")
end)
