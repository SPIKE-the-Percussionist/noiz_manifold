-- noiz manifold
-- v1.0
-- SPIKE the Percussionist
-- manipulate.net
--
-- three closed strings, wrapped
-- around calabi-yau worlds
--
-- E1  page: STRINGS / MAP
-- STRINGS E2 tangle  E3 ring
--         K2 pluck next string
--         K1+K2 pluck all
--         K3 freeze
--         hold K3: drift on/off
-- MAP     E2/E3 roam the shield
--         K2 home    K3 mirror
--         hold K3: drift on/off
--         K1+K2 target: ALL/1/2/3
-- GRID    128 keys = 128 worlds
--         (the shield: top = high)
--         tap a world to go there,
--         tap a lit one to pluck it
--         hold one, tap more: a chord
--         (1st = string 1, 2nd = 2,
--          3rd = 3)
-- ARC     K1+K3 arc page:
--         worlds: 1-3 string worlds,
--                 4 tangle
--         voice:  1-3 intervals,
--                 4 ring
--         levels: 1-3 string levels,
--                 4 live/strings
--         space:  1-3 string effects,
--                 4 the bulk (reverb)
-- LFOS    four of them, each its own
--         sub-page: PARAMS > LFOs
-- DRIFT   the strings move from world
--         to world on their own
--         (PARAMS > drift)

engine.name = "NoizManifold"

local MusicUtil = require "musicutil"
local worlds = include("lib/manifolds")
local SPL = include("lib/splash") -- the NoiZ Temple startup screen

local VERSION = "1.0"
local TAU = math.pi * 2
local LOGMAX = math.log(502)
local SEG = 48
local NS = 3
local STRING_X = { 22, 64, 106 }
local DEFAULT_INTERVAL = { 0, 7, 12 }
local DEFAULT_LEVEL = { 1, 0.8, 0.6 }

local page = 1
local sw = { 1, 1, 1 }       -- v0.4: each string's own world
local target = 0             -- MAP + grid taps move: 0 = all strings, 1..3 = one
local TARGET_NAMES = { [0] = "ALL", "string 1", "string 2", "string 3" }
local roaming = false        -- E2/E3 moving the cursor (don't snap it back)
local cur_x, cur_y = 64, 40
local frozen = false
local shift = false
local k3_down, k3_used = false, false
local k3_id = 0              -- v0.8: which K3 press a hold belongs to
local HOLD_TIME = 0.6         -- hold K3 this long: drift on/off
local transport_running = true
local mirror_flash = 0
local next_string = 1
local amp_level = { 0, 0, 0 }
local pluck_flash = { 0, 0, 0 }

-- grid: one world per key, laid out like the shield
local g = grid.connect()
local GRID_ORIENT = { "portrait", "portrait flipped", "landscape" }
local gC, gR = 8, 16        -- the grid as you hold it: columns, rows
local gkey = {}             -- gkey[r][c] = world index
local gpos = {}             -- gpos[world] = { c, r }
local gback = {}            -- gback[world] = background brightness
local anchor = nil          -- the first key held on the grid { x, y, world }
local chord_n = 0

local voices = {}
for s = 1, NS do voices[s] = { ratios = {}, amps = {}, body = 0, warp = 0, height = 0 } end
local coeffs, vis_coeffs, vis_amps = {}, {}, {}
local phase = { 0, 0, 0 }
local spin = 0
local redraw_metro
local lfo_metro
local amp_polls = {}

local function frac(x) return x - math.floor(x) end
local function hash(a, b, k) return frac(math.sin(a * 12.9898 + b * 78.233 + k * 37.719) * 43758.5453) end

-- map position on the shield: left/right = euler number, up = h11 + h21
local function map_xy(w)
  local chi = 2 * (w.h11 - w.h21)
  local s = chi >= 0 and 1 or -1
  local x = 64 + s * math.sqrt(math.abs(chi) / 960) * 58
  local y = 60 - math.sqrt((w.h11 + w.h21) / 502) * 46
  return x, y
end

local function nearest(x, y)
  local best, bd = 1, math.huge
  for i, w in ipairs(worlds) do
    local d = (w.x - x) ^ 2 + ((w.y - y) * 1.3) ^ 2
    if d < bd then bd, best = d, i end
  end
  return best
end

-- the world decides the strings' body (h11) and warp (h21)
local function build_voice(s, w)
  local v = voices[s]
  local body = math.log(1 + w.h11) / LOGMAX
  local warp = math.log(1 + w.h21) / LOGMAX
  local height = math.log(1 + w.h11 + w.h21) / LOGMAX
  local n = util.clamp(math.floor(1.5 + body * 7), 1, 8)
  local inharm = util.clamp(0.1 + warp * 0.9 - body * 0.4, 0, 1)
  local tilt = 0.5 + (1 - body) * 0.9
  for k = 1, 8 do
    local r = 1
    if k > 1 then
      r = k ^ (1 + inharm * 0.3)
      r = r * (1 + (hash(w.h11, w.h21, k) - 0.5) * inharm * 0.15)
    end
    v.ratios[k] = r
    v.amps[k] = (k <= n) and (1 / k ^ tilt) or 0
  end
  v.body, v.warp, v.height = body, warp, height
  -- the string's loop shape is seeded by its world and the string
  coeffs[s] = coeffs[s] or {}
  for k = 1, 8 do
    coeffs[s][k] = coeffs[s][k] or {}
    for ax = 1, 3 do
      local h1 = hash(w.h11 + ax + s * 17, w.h21, k * 3)
      local h2 = hash(w.h21 + s * 11, w.h11 + ax, k * 5)
      local h3 = hash(w.h11 * ax + s, w.h21 + k, 7)
      coeffs[s][k][ax] = { ca = (h1 * 2 - 1) / k, sa = (h2 * 2 - 1) / k, p = h3 * TAU, dir = h3 > 0.5 and 1 or -1 }
    end
  end
end

local function live_warp(s)
  return util.clamp(voices[s].warp + params:get("tangle"), 0, 1.5)
end

-- v0.9: four LFOs (they replace the v0.6 S&H). Each has a target, a
-- shape, depth, offset, a rate (clock or free) and which strings it moves.
local LFO_N = 4
local LFO_TICK = 1 / 40
local LFO_TARGETS = { "pitch", "brightness", "ring", "tangle", "level", "effect",
  "the bulk", "live/strings", "dust rate", "sample/strings" }  -- v0.9.5: added at the end (PSETs keep their targets)
local LFO_SHAPES = { "sine", "triangle", "saw up", "saw down", "square", "S&H",
  "smooth random" }
local LFO_STRINGS = { "all together", "each its own", "string 1", "string 2", "string 3" }
local LFO_SYNC = { "clock", "free" }
local LFO_CLOCK_NAMES = { "1/4 beat", "1/2 beat", "1 beat", "2 beats", "1 bar", "2 bars",
  "4 bars", "8 bars", "16 bars" }
local LFO_CLOCK_BEATS = { 1 / 4, 1 / 2, 1, 2, 4, 8, 16, 32, 64 }
local lfo = {}
for n = 1, LFO_N do lfo[n] = { base = 0, cyc = {}, from = {}, to = {} } end
local modv, gmod = {}, {}  -- modv[target][string], gmod[target] (master targets)
for d = 1, #LFO_TARGETS do modv[d] = { 0, 0, 0 } gmod[d] = 0 end
local lfo_was = {}         -- targets the LFOs moved last tick
local lfo_act = {}         -- v0.9.1: lfo_act[target][string] = true while an LFO moves it

-- what the LFOs add to a target for one string (-1..1 per LFO, summed)
local function mod(s, d)
  return modv[d][s]
end

-- v0.6: dust rate: from the world (scaled), free, or 0 when clocked
local DUST_MODES = { "world", "free", "clock" }
local DUST_NAMES = { "1/4", "1/2", "1", "2", "4" }
local DUST_BEATS = { 1 / 4, 1 / 2, 1, 2, 4 }

local function dust_dens(s)
  if not params.lookup["dust_mode"] then return 0.3 + voices[s].height * 6 end
  local m = params:get("dust_mode")
  local lm = 2 ^ (mod(s, 9) * 2)
  if m == 1 then return (0.3 + voices[s].height * 6) * params:get("dust_mult") * lm end
  if m == 2 then return params:get("dust_hz") * lm end
  return 0
end

local function send_dens()
  for s = 1, NS do engine.sDens(s - 1, dust_dens(s)) end
end

-- the world's character for one string (everything but the modes)
local function send_warp(s)
  local warp = util.clamp(live_warp(s) + mod(s, 4), 0, 1.5)
  engine.sWarp(s - 1, warp)
  engine.sWarpRate(s - 1, 0.05 + warp * 0.8)
end

local function send_char(s)
  local v = voices[s]
  send_warp(s)
  engine.sDecay(s - 1, (0.5 + v.body * 6) * params:get("ring"))
  engine.sBright(s - 1, util.clamp(0.25 + v.body * 0.6, 0, 1))
  engine.sSpread(s - 1, 0.2 + v.warp * 0.8)
  engine.sDens(s - 1, dust_dens(s))
end

-- v0.4: every string carries its whole world (modes, ring, brightness,
-- warp, spread and dust), not only its modes
local function send_voice(s)
  local v = voices[s]
  for k = 1, 8 do engine.mode(s - 1, k - 1, v.ratios[k], v.amps[k]) end
  send_char(s)
end

local function send_all()
  for s = 1, NS do send_voice(s) end
end

local function send_pitch()
  local root = params:get("root")
  for s = 1, NS do
    engine.freq(s - 1, MusicUtil.note_num_to_freq(root + params:get("s" .. s .. "_interval") + mod(s, 1) * 12))
  end
end

-- v0.9: the LFO-moved sends (brightness and ring go to the engine's own
-- fast modulation inputs, so a long glide doesn't smear them)
local function send_mods(s)
  engine.sBMod(s - 1, mod(s, 2) * 0.5)
  engine.sDMod(s - 1, 2 ^ (mod(s, 3) * 2))
end

local function send_level(s)
  -- v0.9.2: added, like effect and the bulk (was a multiplier: lopsided)
  engine.lvl(s - 1, util.clamp(params:get("s" .. s .. "_level") + mod(s, 5) * 0.5, 0, 1))
end

local function send_fx_amt(s)
  engine.sFxAmt(s - 1, util.clamp(params:get("s" .. s .. "_fx_amt") + mod(s, 6) * 0.5, 0, 1))
end

local function send_bulk()
  engine.bulk(util.clamp(params:get("bulk") + gmod[7] * 0.5, 0, 1))
end

local function send_bal()
  engine.bal(util.clamp(params:get("balance") + gmod[8] * 0.5, 0, 1))
end

local function send_sbal()
  engine.sampBal(util.clamp(params:get("samp_bal") + gmod[10] * 0.5, 0, 1))
end

local function lfo_wave(shape, ph, L, k)
  if shape == 1 then return math.sin(ph * TAU)
  elseif shape == 2 then return ph < 0.5 and (ph * 4 - 1) or (3 - ph * 4)
  elseif shape == 3 then return ph * 2 - 1
  elseif shape == 4 then return 1 - ph * 2
  elseif shape == 5 then return ph < 0.5 and 1 or -1
  elseif shape == 6 then return L.to[k]
  end
  local x = (1 - math.cos(ph * math.pi)) * 0.5   -- smooth random: eased glide
  return L.from[k] + (L.to[k] - L.from[k]) * x
end

-- 40 times a second: work out every LFO, then send what they move
local function lfo_tick()
  if not params.lookup["lfo1_on"] then return end
  for d = 1, #LFO_TARGETS do
    local m = modv[d]
    m[1], m[2], m[3] = 0, 0, 0
    gmod[d] = 0
  end
  local now = {}
  local act = {}
  local beats = clock.get_beats()
  for n = 1, LFO_N do
    local p = "lfo" .. n .. "_"
    if params:get(p .. "on") == 2 then
      local L = lfo[n]
      local d = params:get(p .. "target")
      local shape = params:get(p .. "shape")
      local depth, off = params:get(p .. "depth"), params:get(p .. "offset")
      local st = params:get(p .. "strings")
      local x
      if params:get(p .. "sync") == 1 then
        x = beats / LFO_CLOCK_BEATS[params:get(p .. "rate_clock")]
      else
        L.base = (L.base + LFO_TICK * params:get(p .. "rate")) % 1000
        x = L.base
      end
      local first = true
      for s = 1, NS do
        if st <= 2 or st - 2 == s then
          local each = (st == 2)
          local k = each and s or 1      -- each its own: own phase, own randoms
          local xs = x + (each and (s - 1) / 3 or 0)
          local c = math.floor(xs)
          local ph = xs - c
          if L.cyc[k] ~= c then
            L.cyc[k] = c
            L.from[k] = L.to[k] or 0
            L.to[k] = math.random() * 2 - 1
          end
          local out = lfo_wave(shape, ph, L, k) * depth + off
          -- S&H on pitch lands on semitones
          if d == 1 and shape == 6 then out = math.floor(out * 12 + 0.5) / 12 end
          modv[d][s] = modv[d][s] + out
          if first then
            gmod[d] = gmod[d] + out
            first = false
          end
          now[d] = true
          act[d] = act[d] or {}
          act[d][s] = true
        end
      end
    end
  end
  for d = 1, #LFO_TARGETS do
    if now[d] or lfo_was[d] then
      if d == 1 then send_pitch()
      elseif d == 2 or d == 3 then for s = 1, NS do send_mods(s) end
      elseif d == 4 then for s = 1, NS do send_warp(s) end
      elseif d == 5 then for s = 1, NS do send_level(s) end
      elseif d == 6 then for s = 1, NS do send_fx_amt(s) end
      elseif d == 7 then send_bulk()
      elseif d == 8 then send_bal()
      elseif d == 10 then send_sbal()
      else send_dens() end
    end
  end
  lfo_was = now
  lfo_act = act
end

-- v0.9.1: is an LFO moving this target (on this string, or on any)?
local function lfo_moving(d, s)
  local a = lfo_act[d]
  if not a then return false end
  if s then return a[s] == true end
  return true
end

-- only the rate that fits the rate mode shows in PARAMS
local function lfo_rate_vis(n)
  local p = "lfo" .. n .. "_"
  if params:get(p .. "sync") == 1 then
    params:show(p .. "rate_clock")
    params:hide(p .. "rate")
  else
    params:hide(p .. "rate_clock")
    params:show(p .. "rate")
  end
  if _menu and _menu.rebuild_params then _menu.rebuild_params() end
end

-- clocked dust: each string may get a hit on every step (chance)
local function dust_loop()
  while true do
    if params:get("dust_mode") ~= 3 then
      clock.sync(1)
    else
      clock.sync(DUST_BEATS[params:get("dust_div")])
      if params:get("internal") > 0 then
        local dp = params:get("dust_depth")
        for s = 1, NS do
          if math.random() < util.clamp(params:get("dust_chance") * (1 + mod(s, 9)), 0, 1) then
            engine.dustHit(s - 1, 1 - dp + dp * math.random())
          end
        end
      end
    end
  end
end

-- v0.6: one effect per string; delay time and autopan cycle follow the clock
local FX_NAMES = { "delay", "fold", "autopan" }
local DELAY_NAMES = { "1/4", "1/3", "1/2", "3/4", "1" }
local DELAY_BEATS = { 1 / 4, 1 / 3, 1 / 2, 3 / 4, 1 }
local PAN_NAMES = { "1", "2", "4", "8", "16" }
local PAN_BEATS = { 1, 2, 4, 8, 16 }
local last_tempo = 0

local function send_tempo_fx()
  if not params.lookup["delay_beats"] then return end
  local bs = clock.get_beat_sec()
  engine.dtime(util.clamp(DELAY_BEATS[params:get("delay_beats")] * bs, 0.01, 1.99))
  engine.panRate(1 / (PAN_BEATS[params:get("pan_beats")] * bs))
  last_tempo = clock.get_tempo()
end

local function split()
  return not (sw[1] == sw[2] and sw[2] == sw[3])
end

-- the string whose world is "in focus": the target, or string 1 when
-- all three share a world; nil when ALL is the target and they are apart
local function focus_string()
  if target ~= 0 then return target end
  if not split() then return 1 end
end

local function sync_cursor()
  local w = worlds[sw[target ~= 0 and target or 1]]
  cur_x, cur_y = w.x, w.y
end

local function set_string(s, i)
  sw[s] = i
  build_voice(s, worlds[i])
  send_voice(s)
end

-- all three strings to one world
local function go_all(i)
  params:set("world", i, true)
  for s = 1, NS do params:set("s" .. s .. "_world", i) end
end

-- the target (all, or one string) to a world
local function go(i)
  if target == 0 then go_all(i) else params:set("s" .. target .. "_world", i) end
end

local function mirror_of(i)
  local w = worlds[i]
  for j, m in ipairs(worlds) do
    if m.h11 == w.h21 and m.h21 == w.h11 then return j end
  end
end

local function do_pluck(s)
  engine.pluck(s - 1)
  pluck_flash[s] = 1
end

local function pluck_next()
  do_pluck(next_string)
  next_string = next_string % NS + 1
end

local function pluck_all()
  for s = 1, NS do do_pluck(s) end
end

-- each targeted string flips to its own world's mirror twin
local function mirror()
  for s = 1, NS do
    if target == 0 or target == s then
      local m = mirror_of(sw[s])
      if m then
        mirror_flash = 1
        if m ~= sw[s] then params:set("s" .. s .. "_world", m) end
      end
    end
  end
  if not split() then params:set("world", sw[1], true) end
end

-- v0.8: DRIFT. the strings move from world to world on their own.
-- path "chosen": round the worlds you chose (a world counts as chosen once
-- a string has stayed on it for a moment, so roaming past doesn't count).
-- path "wander": to a neighbouring world on the shield (as on the grid).
local DRIFT_PATHS = { "chosen", "wander" }
local DRIFT_TIMING = { "clock", "free" }
local DRIFT_STRINGS = { "each its own", "all together" }
-- v0.9.6: any whole number of bars, 1 to 16 (was 1/2/4/8/16: the old
-- option list, kept here to read older PSETs)
local OLD_DRIFT_BARS = { 1, 2, 4, 8, 16 }
local SETTLE = 1.0           -- seconds on a world before it counts as chosen
local drifting = false       -- drift itself is moving a string
local trail = {}             -- the chosen worlds, oldest first
local settle = {}            -- settle[s] = { world, since }
local drift_last = {}        -- where each string drifted from (wander)
local drift_due = {}         -- free timing: when each string moves next
local drift_turn = 1         -- clock timing, each its own: whose turn
local arc_note = 0           -- the flash box on screen (fades 1 -> 0)
local note_text = ""         -- and what it says

local function drift_on()
  return params.lookup["drift"] ~= nil and params:get("drift") == 2
end

local function flash(t)
  note_text = t
  arc_note = 1
end

local function trail_add(i)
  for k = #trail, 1, -1 do
    if trail[k] == i then table.remove(trail, k) end
  end
  table.insert(trail, i)
  local n = params.lookup["drift_len"] and params:get("drift_len") or 4
  while #trail > n do table.remove(trail, 1) end
end

-- called ~15 times a second: a world a string has sat on counts as chosen
local function drift_settle()
  local now = util.time()
  for s = 1, NS do
    local st = settle[s]
    if st and st[1] == sw[s] and now - st[2] >= SETTLE then
      trail_add(st[1])
      settle[s] = nil
    end
  end
end

-- the next world for string s, or nil to stay
local function drift_next(s)
  local here = sw[s]
  if params:get("drift_path") == 1 then
    if #trail < 2 then return nil end
    for k, i in ipairs(trail) do
      if i == here then return trail[k % #trail + 1] end
    end
    return trail[1]
  end
  local p = gpos[here]
  if not p then return nil end
  local near = {}
  for dr = -1, 1 do
    for dc = -1, 1 do
      if dr ~= 0 or dc ~= 0 then
        local row = gkey[p[2] + dr]
        local i = row and row[p[1] + dc]
        if i then table.insert(near, i) end
      end
    end
  end
  -- don't step straight back if there's anywhere else to go
  for k = #near, 1, -1 do
    if near[k] == drift_last[s] and #near > 1 then table.remove(near, k) end
  end
  if #near == 0 then return nil end
  return near[math.random(#near)]
end

local function drift_hold(s)
  return params:get("drift_hold") * (0.5 + voices[s].height * 1.5)  -- giants linger
end

local function drift_move(s, i)
  if not i or i == sw[s] then return end
  drift_last[s] = sw[s]
  drifting = true
  params:set("s" .. s .. "_world", i)
  drifting = false
end

local function drift_step(s)
  if params:get("drift_strings") == 2 then
    local i = drift_next(1)
    for t = 1, NS do drift_move(t, i) end
  else
    drift_move(s, drift_next(s))
  end
end

local function drift_reset()
  local now = util.time()
  for s = 1, NS do drift_due[s] = now + drift_hold(s) end
  drift_turn = 1
end

-- the glide the engine uses: drift has its own (usually longer) one
local function apply_glide()
  if not params.lookup["drift_glide"] then return end
  engine.glide(drift_on() and params:get("drift_glide") or params:get("glide"))
end

local function drift_loop()
  while true do
    if drift_on() and params:get("drift_timing") == 1 then
      clock.sync(params:get("drift_bars") * 4)
      if drift_on() and params:get("drift_timing") == 1 then
        if params:get("drift_strings") == 2 then
          drift_step(1)
        else          -- each its own: the strings take turns
          drift_step(drift_turn)
          drift_turn = drift_turn % NS + 1
        end
      end
    else
      clock.sleep(0.1)
      if drift_on() then
        local now = util.time()
        local last = params:get("drift_strings") == 2 and 1 or NS
        for s = 1, last do
          if now >= (drift_due[s] or 0) then
            drift_step(s)
            drift_due[s] = now + drift_hold(s)
          end
        end
      end
    end
  end
end

local function drift_toggle()
  params:set("drift", drift_on() and 1 or 2)
  local t = "drift off"
  if drift_on() then
    t = "drift: " .. DRIFT_PATHS[params:get("drift_path")]
    if params:get("drift_path") == 1 and #trail < 2 then t = "drift: choose 2 worlds" end
  end
  flash(t)
end

-- clock: optional plucks (strings in turn), follows MIDI clock start/stop
local PLUCK_NAMES = { "off", "1/4", "1/2", "1", "2", "4" }
local PLUCK_BEATS = { 0, 1 / 4, 1 / 2, 1, 2, 4 }

local function pluck_loop()
  while true do
    local b = PLUCK_BEATS[params:get("pluck_every")]
    if b == 0 then
      clock.sync(1)
    else
      clock.sync(b)
      if transport_running then pluck_next() end
    end
  end
end

function clock.transport.start() transport_running = true end
function clock.transport.stop() transport_running = false end

local function is_audio(f)
  if not f or f == "" or f == "-" then return false end
  local ext = f:lower():match("%.(%w+)$")
  return ext == "wav" or ext == "aif" or ext == "aiff" or ext == "flac"
end

-- (a grid can arrive before the params exist: portrait until then)
local function orient()
  return params.lookup["grid_orient"] and params:get("grid_orient") or 1
end

-- sort the worlds by height (h11 + h21) into rows, top row highest,
-- each row left to right by euler number (as on the MAP page)
local function grid_layout()
  local o = orient()
  local dc, dr = g.cols, g.rows
  if dc == 0 or dr == 0 then dc, dr = 16, 8 end
  if o == 3 then gC, gR = dc, dr else gC, gR = dr, dc end
  local function height(i) return worlds[i].h11 + worlds[i].h21 end
  local order = {}
  for i = 1, #worlds do order[i] = i end
  table.sort(order, function(a, b)     -- high first; twins side by side
    local ha, hb = height(a), height(b)
    if ha ~= hb then return ha > hb end
    local ma = math.max(worlds[a].h11, worlds[a].h21)
    local mb = math.max(worlds[b].h11, worlds[b].h21)
    if ma ~= mb then return ma > mb end
    return worlds[a].h11 > worlds[b].h11
  end)
  local n = gC * gR
  local rows = {}
  if n < #order then          -- a smaller grid: an even spread of the worlds
    for r = 1, gR do
      rows[r] = {}
      for c = 1, gC do
        local k = (r - 1) * gC + c
        table.insert(rows[r], order[math.floor((k - 1) * #order / n) + 1])
      end
    end
  else
    -- v0.3.1: rows are built from whole mirror pairs, so every twin sits
    -- mirrored across its own row; a self-mirror world fills an odd gap
    local units, used = {}, {}
    for _, i in ipairs(order) do
      if not used[i] then
        local t = mirror_of(i) or i
        if t == i then table.insert(units, { i }) else table.insert(units, { i, t }) end
        used[i], used[t] = true, true
      end
    end
    local row = {}
    while #units > 0 do
      local free = gC - #row
      local k = 1
      if #units[1] > free then
        for j = 2, #units do
          if #units[j] <= free then k = j break end
        end
      end
      local u = table.remove(units, k)
      for _, i in ipairs(u) do
        if #row == gC then table.insert(rows, row) row = {} end
        table.insert(row, i)
      end
      if #row == gC then table.insert(rows, row) row = {} end
    end
    if #row > 0 then table.insert(rows, row) end
  end
  gkey, gpos = {}, {}
  for r = 1, gR do
    local row = rows[r] or {}
    table.sort(row, function(a, b)
      local ca, cb = worlds[a].h11 - worlds[a].h21, worlds[b].h11 - worlds[b].h21
      if ca ~= cb then return ca < cb end
      -- v0.3.2: same euler number: left half by h11 up, right half by h21
      -- down, so twins land exactly mirrored (v0.3.1 swapped two pairs)
      if ca < 0 then return worlds[a].h11 < worlds[b].h11 end
      return worlds[a].h21 > worlds[b].h21
    end)
    gkey[r] = {}
    for c, i in ipairs(row) do
      gkey[r][c] = i
      gpos[i] = { c, r }
    end
  end
  for i, w in ipairs(worlds) do
    gback[i] = 2 + math.floor(math.log(1 + w.h11) / LOGMAX * 3 + 0.5)   -- more body, a little brighter
  end
end

-- as you hold it <-> the grid's own x / y
local function grid_to_dev(c, r)
  local o = orient()
  if o == 1 then return r, gC + 1 - c
  elseif o == 2 then return gR + 1 - r, c end
  return c, r
end

local function dev_to_grid(x, y)
  local o = orient()
  if o == 1 then return gC + 1 - y, x
  elseif o == 2 then return y, gR + 1 - x end
  return x, y
end

local function grid_redraw()
  g:all(0)
  for r = 1, gR do
    local row = gkey[r]
    if row then
      for c, i in pairs(row) do
        local x, y = grid_to_dev(c, r)
        g:led(x, y, gback[i])
      end
    end
  end
  -- v0.8: drifting round the chosen worlds: they glow a little
  if drift_on() and params:get("drift_path") == 1 then
    for _, i in ipairs(trail) do
      if gpos[i] then
        local x, y = grid_to_dev(gpos[i][1], gpos[i][2])
        g:led(x, y, 6)
      end
    end
  end
  -- mirror twin at half glow, for the world in focus
  local fs = focus_string()
  if fs then
    local m = mirror_of(sw[fs])
    if m and m ~= sw[fs] and gpos[m] then
      local x, y = grid_to_dev(gpos[m][1], gpos[m][2])
      g:led(x, y, 8)
    end
  end
  -- each string's world pulses with that string's own sound
  local glow = {}
  for s = 1, NS do
    local i = sw[s]
    glow[i] = (glow[i] or 0) + amp_level[s] * 6 + pluck_flash[s] * 4
  end
  for i, a in pairs(glow) do
    if gpos[i] then
      local x, y = grid_to_dev(gpos[i][1], gpos[i][2])
      g:led(x, y, util.clamp(math.floor(11 + a), 11, 15))
    end
  end
  g:refresh()
end

-- screen sleep: grid and arc playing count as activity
-- (norns only counts its own keys and encoders)
local function wake()
  if params.lookup["screen_wake"] and params:get("screen_wake") ~= 3 then screen.ping() end
end

-- tap: the target goes to that world (a lit world: pluck what's on it)
-- hold one world and tap more: a chord of worlds, in the order pressed:
-- held key = string 1, next tap = string 2, next = string 3
g.key = function(x, y, z)
  if SPL.active then
    if z == 1 then SPL.skip() end
    return
  end
  local c, r = dev_to_grid(x, y)
  local i = gkey[r] and gkey[r][c]
  if z == 0 then
    if anchor and anchor[1] == x and anchor[2] == y then anchor = nil end
    return
  end
  if not i then return end
  wake()
  if anchor == nil then
    anchor = { x, y, i }
    chord_n = 1
    local hit = false
    for s = 1, NS do
      if (target == 0 or target == s) and sw[s] == i then
        do_pluck(s)
        hit = true
      end
    end
    if not hit then go(i) end
  else
    chord_n = chord_n + 1
    if chord_n <= NS then
      if chord_n == 2 then params:set("s1_world", anchor[3]) end
      params:set("s" .. chord_n .. "_world", i)
      params:set("world", sw[1], true)
    end
  end
end

grid.add = function() grid_layout() end

-- arc: three pages. rings 1-3 = one per string, ring 4 = a shared control
local ar = arc.connect()
local ARC_PAGES = { "worlds", "voice", "levels", "space" }
local ARC_R4 = { "tangle", "ring", "glide", "root" }
local ARC_R4_3 = { "live/strings", "sample/strings" }  -- v0.9.5: levels page ring 4
local ARC_SENS = { "slow", "medium", "fast" }
local ARC_SENS_F = { 0.5, 1, 2 }
local ARC_ORIENT = { "portrait", "landscape", "portrait flipped" }
local ARC_TURN = { -90, 0, 90 }     -- degrees: where the arc's own top sits
local SCREEN_WAKE = { "grid/arc wake", "never sleep", "norns default" }
local wake_t = 0
local arc_page = 1
local arc_acc = { 0, 0, 0, 0 }
local arc_t = 0
local arc_order, arc_rank = {}, {}

-- worlds in a line, small to giant (as on the grid: near to far)
local function arc_build_order()
  for i = 1, #worlds do arc_order[i] = i end
  table.sort(arc_order, function(x, y)
    local wx, wy = worlds[x], worlds[y]
    local hx, hy = wx.h11 + wx.h21, wy.h11 + wy.h21
    if hx ~= hy then return hx < hy end
    local cx, cy = wx.h11 - wx.h21, wy.h11 - wy.h21
    if cx ~= cy then return cx < cy end
    return x < y
  end)
  for r, i in ipairs(arc_order) do arc_rank[i] = r end
end

local function arc_sens()
  return params.lookup["arc_sens"] and ARC_SENS_F[params:get("arc_sens")] or 1
end

-- whole steps out of many small arc ticks
local function arc_steps(n, d, ticks)
  arc_acc[n] = arc_acc[n] + d
  local t = ticks / arc_sens()
  local st = 0
  while arc_acc[n] >= t do arc_acc[n] = arc_acc[n] - t st = st + 1 end
  while arc_acc[n] <= -t do arc_acc[n] = arc_acc[n] + t st = st - 1 end
  return st
end

local function arc_ring4_id()
  if arc_page == 3 then
    return (params.lookup["arc_r4_3"] and params:get("arc_r4_3") == 2) and "samp_bal" or "balance"
  end
  if arc_page == 4 then return "bulk" end
  local id = ARC_R4[params:get(arc_page == 1 and "arc_r4_1" or "arc_r4_2")]
  if id == "glide" and drift_on() then return "drift_glide" end
  return id
end

local function arc_next_page()
  arc_page = arc_page % #ARC_PAGES + 1
  arc_acc = { 0, 0, 0, 0 }
  flash("arc: " .. ARC_PAGES[arc_page])
end

ar.delta = function(n, d)
  if SPL.active then SPL.skip() return end
  if not params.lookup["arc_sens"] then return end
  wake()
  if n == 4 then
    local id = arc_ring4_id()
    if id == "root" then
      local st = arc_steps(4, d, 40)
      if st ~= 0 then params:delta("root", st) end
    else
      params:delta(id, d * 0.1 * arc_sens())
    end
    return
  end
  if n > NS then return end
  if arc_page == 1 then
    local st = arc_steps(n, d, 24)
    if st ~= 0 then
      local r = util.clamp(arc_rank[sw[n]] + st, 1, #arc_order)
      params:set("s" .. n .. "_world", arc_order[r])
    end
  elseif arc_page == 2 then
    local st = arc_steps(n, d, 40)
    if st ~= 0 then params:delta("s" .. n .. "_interval", st) end
  elseif arc_page == 3 then
    params:delta("s" .. n .. "_level", d * 0.1 * arc_sens())
  else
    params:delta("s" .. n .. "_fx_amt", d * 0.1 * arc_sens())
  end
end

-- 0 degrees = top as you hold the arc, clockwise; 64 leds
local function led_at(deg)
  local o = params.lookup["arc_orient"] and ARC_TURN[params:get("arc_orient")] or -90
  return math.floor(((deg + o) % 360) / 360 * 64 + 0.5) % 64 + 1
end

-- the dry live input belongs to the live / strings balance: the norns
-- monitor is muted while the script runs (restored on exit)
local function apply_monitor()
  if params:get("monitor_mute") == 1 then
    audio.level_monitor(0)
  else
    audio.level_monitor(util.dbamp(norns.state.mix.monitor))
  end
end

local function arc_glow(s)
  return util.clamp(math.floor(11 + amp_level[s] * 6 + pluck_flash[s] * 4), 11, 15)
end

-- a 270 degree track (7 o'clock to 5 o'clock), v 0..1 filled from the left
local function arc_uni(n, v, tip)
  for k = 0, 48 do
    ar:led(n, led_at(-135 + k * 270 / 48), (k / 48 <= v) and 6 or 1)
  end
  ar:led(n, led_at(-135 + v * 270), tip)
end

-- bipolar: v -1..1 filled out from the top
local function arc_bi(n, v, tip)
  for k = -24, 24 do
    local f = k / 24
    local on = (v >= 0 and f >= 0 and f <= v) or (v < 0 and f <= 0 and f >= v)
    ar:led(n, led_at(k * 135 / 24), on and 6 or 1)
  end
  ar:led(n, led_at(v * 135), tip)
end

-- semitones lo..hi on the 270 degree track: octaves of ref bright,
-- the fifth above each one dim
local function arc_semi(n, v, lo, hi, ref, tip)
  for st = lo, hi do
    local d = (st - ref) % 12
    local l = (d == 0) and 5 or ((d == 7) and 2 or 0)
    if l > 0 then ar:led(n, led_at(-135 + (st - lo) / (hi - lo) * 270), l) end
  end
  ar:led(n, led_at(-135 + (v - lo) / (hi - lo) * 270), tip)
end

-- v0.9.1: the LFO ghost: where an LFO is pushing the value right now.
-- the track and the bright tip stay where you set it
local GHOST = 9
local function ghost_uni(n, v)
  ar:led(n, led_at(-135 + util.clamp(v, 0, 1) * 270), GHOST)
end
local function ghost_bi(n, v)
  ar:led(n, led_at(util.clamp(v, -1, 1) * 135), GHOST)
end
local function ghost_semi(n, v, lo, hi)
  ar:led(n, led_at(-135 + (util.clamp(v, lo, hi) - lo) / (hi - lo) * 270), GHOST)
end

-- a string's world: where it sits from small to giant, its mirror twin faint
local function arc_world(n)
  local N = #arc_order
  local function deg(r) return -135 + (r - 1) / (N - 1) * 270 end
  for k = 0, 48 do ar:led(n, led_at(-135 + k * 270 / 48), 1) end
  local m = mirror_of(sw[n])
  if m and m ~= sw[n] then ar:led(n, led_at(deg(arc_rank[m])), 5) end
  ar:led(n, led_at(deg(arc_rank[sw[n]])), arc_glow(n))
end

local function arc_redraw()
  if #arc_order == 0 or not params.lookup["arc_sens"] then return end
  arc_t = arc_t + 1
  ar:all(0)
  for n = 1, NS do
    if arc_page == 1 then
      arc_world(n)
    elseif arc_page == 2 then
      local iv = params:get("s" .. n .. "_interval")
      arc_semi(n, iv, -24, 24, 0, arc_glow(n))
      if lfo_moving(1, n) then
        ghost_semi(n, iv + mod(n, 1) * 12, -24, 24)
        ar:led(n, led_at(-135 + (iv + 24) / 48 * 270), arc_glow(n))
      end
    elseif arc_page == 3 then
      local lv = params:get("s" .. n .. "_level")
      arc_uni(n, lv, arc_glow(n))
      if lfo_moving(5, n) then
        ghost_uni(n, lv + mod(n, 5) * 0.5)
        ar:led(n, led_at(-135 + lv * 270), arc_glow(n))
      end
    else
      local fa = params:get("s" .. n .. "_fx_amt")
      arc_uni(n, fa, arc_glow(n))
      if lfo_moving(6, n) then
        ghost_uni(n, fa + mod(n, 6) * 0.5)
        ar:led(n, led_at(-135 + fa * 270), arc_glow(n))
      end
    end
  end
  local id = arc_ring4_id()
  if id == "tangle" then
    -- the tip shimmers faster as the warp goes up
    local t = params:get("tangle")
    local sh = math.abs(math.sin(arc_t * (0.1 + math.abs(t) * 0.5)))
    local tip = math.floor(10 + sh * 5)
    arc_bi(4, t, tip)
    if lfo_moving(4) then
      ghost_bi(4, t + gmod[4])
      ar:led(4, led_at(t * 135), tip)
    end
  elseif id == "root" then
    arc_semi(4, params:get("root"), 24, 72, 24, 15)
  else
    local raw = params:get_raw(id)
    arc_uni(4, raw, 15)
    local g
    if id == "bulk" and lfo_moving(7) then g = raw + gmod[7] * 0.5
    elseif id == "balance" and lfo_moving(8) then g = raw + gmod[8] * 0.5
    elseif id == "samp_bal" and lfo_moving(10) then g = raw + gmod[10] * 0.5
    elseif id == "ring" and lfo_moving(3) then
      local p = params:lookup_param("ring")
      g = p.controlspec:unmap(util.clamp(params:get("ring") * 2 ^ (gmod[3] * 2), 0.1, 4))
    end
    if g then
      ghost_uni(4, g)
      ar:led(4, led_at(-135 + raw * 270), 15)
    end
  end
  ar:refresh()
end

local function setup_params()
  params:add_separator("noiz_manifold", "noiz manifold")
  params:add_number("world", "world (all strings)", 1, #worlds, 1, function(p) return worlds[p:get()].name end)
  params:set_action("world", function(v)
    for s = 1, NS do params:set("s" .. s .. "_world", v) end
  end)
  params:add_number("root", "root note", 24, 72, 45, function(p) return MusicUtil.note_num_to_name(p:get(), true) end)
  params:set_action("root", function() send_pitch() end)
  params:add_control("tangle", "tangle", controlspec.new(-1, 1, "lin", 0.01, 0))
  params:set_action("tangle", function() send_all() end)
  params:add_control("ring", "ring", controlspec.new(0.1, 4, "exp", 0.01, 1, "x"))
  params:set_action("ring", function() send_all() end)
  params:add_control("glide", "glide", controlspec.new(0, 10, "lin", 0.1, 1.5, "s"))
  params:set_action("glide", function() apply_glide() end)
  params:add_option("pluck_every", "auto pluck (beats)", PLUCK_NAMES, 1)
  params:add_option("grid_orient", "grid", GRID_ORIENT, 1)
  params:set_action("grid_orient", function() grid_layout() end)

  params:add_separator("nm_drift", "drift")
  params:add_option("drift", "drift", { "off", "on" }, 1)
  params:set_action("drift", function() drift_reset() apply_glide() end)
  params:add_option("drift_path", "drift path", DRIFT_PATHS, 1)
  params:add_option("drift_strings", "drift strings", DRIFT_STRINGS, 1)
  params:add_option("drift_timing", "drift timing", DRIFT_TIMING, 1)
  params:add_number("drift_bars", "drift every (bars)", 1, 16, 2)
  params:add_control("drift_hold", "drift hold (free)", controlspec.new(1, 60, "exp", 0.1, 8, "s"))
  params:set_action("drift_hold", function() drift_reset() end)
  params:add_control("drift_glide", "drift glide", controlspec.new(0, 20, "lin", 0.1, 4, "s"))
  params:set_action("drift_glide", function() apply_glide() end)
  params:add_number("drift_len", "chosen worlds (max)", 2, 8, 4)
  params:set_action("drift_len", function(v)
    while #trail > v do table.remove(trail, 1) end
  end)

  params:add_separator("nm_strings", "strings")
  for s = 1, NS do
    params:add_number("s" .. s .. "_world", "string " .. s .. " world", 1, #worlds, 1,
      function(p) return worlds[p:get()].name end)
    params:set_action("s" .. s .. "_world", function(v)
      set_string(s, v)
      if not drifting then settle[s] = { v, util.time() } end
      if not split() then params:set("world", sw[1], true) end
      if not roaming then sync_cursor() end
    end)
    params:add_number("s" .. s .. "_interval", "string " .. s .. " interval", -24, 24, DEFAULT_INTERVAL[s],
      function(p) return string.format("%+d st", p:get()) end)
    params:set_action("s" .. s .. "_interval", function() send_pitch() end)
    params:add_control("s" .. s .. "_level", "string " .. s .. " level", controlspec.new(0, 1, "lin", 0.01, DEFAULT_LEVEL[s]))
    params:set_action("s" .. s .. "_level", function() send_level(s) end)
  end

  params:add_separator("nm_exciters", "exciters")
  params:add_control("in_amp", "live input", controlspec.new(0, 1, "lin", 0.01, 0.5))
  params:set_action("in_amp", function(v) engine.inAmp(v) end)
  params:add_file("sample", "sample", _path.audio)
  params:set_action("sample", function(f) if is_audio(f) then engine.loadSample(f) end end)
  params:add_control("samp_amp", "sample level", controlspec.new(0, 1, "lin", 0.01, 0))
  params:set_action("samp_amp", function(v) engine.sampAmp(v) end)
  params:add_control("samp_rate", "sample speed", controlspec.new(0.25, 2, "exp", 0.01, 1, "x"))
  params:set_action("samp_rate", function(v) engine.sampRate(v) end)
  params:add_control("internal", "dust noise", controlspec.new(0, 1, "lin", 0.01, 0))
  params:set_action("internal", function(v) engine.internal(v) end)
  params:add_option("dust_mode", "dust timing", DUST_MODES, 1)
  params:set_action("dust_mode", function() send_dens() end)
  params:add_control("dust_mult", "dust rate (world)", controlspec.new(0.25, 4, "exp", 0.01, 1, "x"))
  params:set_action("dust_mult", function() send_dens() end)
  params:add_control("dust_hz", "dust rate (free)", controlspec.new(0.1, 20, "exp", 0.01, 2, "/s"))
  params:set_action("dust_hz", function() send_dens() end)
  params:add_option("dust_div", "dust every (beats)", DUST_NAMES, 3)
  params:add_control("dust_chance", "dust chance (clock)", controlspec.new(0, 1, "lin", 0.01, 1))
  params:add_control("dust_depth", "dust depth", controlspec.new(0, 1, "lin", 0.01, 1))
  params:set_action("dust_depth", function(v) engine.dustDepth(v) end)

  params:add_separator("nm_lfos", "LFOs")
  for n = 1, LFO_N do
    local p = "lfo" .. n .. "_"
    params:add_group("nm_lfo" .. n, "LFO " .. n, 9)
    params:add_option(p .. "on", "on/off", { "off", "on" }, 1)
    params:add_option(p .. "target", "target", LFO_TARGETS, n)
    params:add_option(p .. "shape", "shape", LFO_SHAPES, n == 1 and 6 or 1)
    params:add_control(p .. "depth", "depth", controlspec.new(0, 1, "lin", 0.01, 0.3))
    params:add_control(p .. "offset", "offset", controlspec.new(-1, 1, "lin", 0.01, 0))
    params:add_option(p .. "sync", "sync", LFO_SYNC, 1)
    params:set_action(p .. "sync", function() lfo_rate_vis(n) end)
    params:add_option(p .. "rate_clock", "rate", LFO_CLOCK_NAMES, 3)
    params:add_control(p .. "rate", "rate", controlspec.new(0.01, 10, "exp", 0, 0.5, "Hz"))
    params:add_option(p .. "strings", "strings", LFO_STRINGS, 1)
  end

  params:add_separator("nm_fx", "effects")
  for s = 1, NS do
    params:add_option("s" .. s .. "_fx", "string " .. s .. " effect", FX_NAMES, s)
    params:set_action("s" .. s .. "_fx", function(v) engine.sFx(s - 1, v - 1) end)
    params:add_control("s" .. s .. "_fx_amt", "string " .. s .. " amount", controlspec.new(0, 1, "lin", 0.01, 0))
    params:set_action("s" .. s .. "_fx_amt", function() send_fx_amt(s) end)
  end
  params:add_option("delay_beats", "delay time (beats)", DELAY_NAMES, 3)
  params:set_action("delay_beats", function() send_tempo_fx() end)
  params:add_control("delay_fb", "delay feedback", controlspec.new(0, 0.9, "lin", 0.01, 0.4))
  params:set_action("delay_fb", function(v) engine.fb(v) end)
  params:add_control("fold_drive", "fold drive", controlspec.new(0, 1, "lin", 0.01, 0.5))
  params:set_action("fold_drive", function(v) engine.foldDrive(v) end)
  params:add_option("pan_beats", "autopan cycle (beats)", PAN_NAMES, 3)
  params:set_action("pan_beats", function() send_tempo_fx() end)
  params:add_control("bulk", "the bulk (reverb)", controlspec.new(0, 1, "lin", 0.01, 0))
  params:set_action("bulk", function() send_bulk() end)
  params:add_control("bulk_damp", "bulk damping", controlspec.new(0, 1, "lin", 0.01, 0.5))
  params:set_action("bulk_damp", function(v) engine.bulkDamp(v) end)

  params:add_separator("nm_arc", "arc")
  params:add_option("arc_orient", "arc", ARC_ORIENT, 1)
  params:add_option("arc_sens", "arc speed", ARC_SENS, 3)
  params:add_option("arc_r4_1", "ring 4, page 1", ARC_R4, 1)
  params:add_option("arc_r4_2", "ring 4, page 2", ARC_R4, 2)
  params:add_option("arc_r4_3", "ring 4, page 3", ARC_R4_3, 1)

  params:add_separator("nm_out", "output")
  params:add_control("balance", "live / strings", controlspec.new(0, 1, "lin", 0.01, 0), function(p)
    local v = p:get()
    if v <= 0 then return "strings" elseif v >= 1 then return "live" end
    return string.format("%d%% live", math.floor(v * 100 + 0.5))
  end)
  params:set_action("balance", function() send_bal() end)
  params:add_control("samp_bal", "sample / strings", controlspec.new(0, 1, "lin", 0.01, 0), function(p)
    local v = p:get()
    if v <= 0 then return "strings" elseif v >= 1 then return "sample" end
    return string.format("%d%% sample", math.floor(v * 100 + 0.5))
  end)
  params:set_action("samp_bal", function() send_sbal() end)
  params:add_option("monitor_mute", "norns monitor", { "muted", "as in LEVELS" }, 1)
  params:set_action("monitor_mute", function() apply_monitor() end)
  params:add_control("drive", "drive", controlspec.new(0, 1, "lin", 0.01, 0.1))
  params:set_action("drive", function(v) engine.drive(v) end)
  params:add_control("level", "level", controlspec.new(0, 1, "lin", 0.01, 0.6))
  params:set_action("level", function(v) engine.amp(v) end)
  params:add_option("screen_wake", "screen sleep", SCREEN_WAKE, 1)
end

function init()
  for _, w in ipairs(worlds) do w.x, w.y = map_xy(w) end
  arc_build_order()
  for s = 1, NS do
    build_voice(s, worlds[1])
    vis_amps[s] = {}
    for k = 1, 8 do vis_amps[s][k] = voices[s].amps[k] end
    vis_coeffs[s] = {}
    for k = 1, 8 do
      vis_coeffs[s][k] = {}
      for ax = 1, 3 do
        local c = coeffs[s][k][ax]
        vis_coeffs[s][k][ax] = { ca = c.ca, sa = c.sa, p = c.p, dir = c.dir }
      end
    end
  end

  setup_params()
  params:bang()
  for n = 1, LFO_N do lfo_rate_vis(n) end

  -- PSETs from before v0.4 have one world: give it to all three strings
  params.action_read = function(filename)
    local has, old_every, has_bars = false, nil, false
    local f = io.open(filename, "r")
    if f then
      for line in f:lines() do
        if line:find("s1_world", 1, true) then has = true end
        if line:find("drift_bars", 1, true) then has_bars = true end
        local oe = line:match("drift_every%D+(%d+)")
        if oe then old_every = tonumber(oe) end
      end
      f:close()
    end
    if not has then go_all(params:get("world")) end
    -- PSETs from before v0.9.6 saved drift every as an option (1/2/4/8/16)
    if old_every and not has_bars and OLD_DRIFT_BARS[old_every] then
      params:set("drift_bars", OLD_DRIFT_BARS[old_every])
    end
    sync_cursor()
  end

  for s = 1, NS do
    amp_polls[s] = poll.set("amp" .. s, function(v) amp_level[s] = v end)
    amp_polls[s].time = 1 / 15
    amp_polls[s]:start()
  end

  grid_layout()
  clock.run(pluck_loop)
  clock.run(dust_loop)
  clock.run(drift_loop)
  lfo_metro = metro.init(lfo_tick, LFO_TICK)
  lfo_metro:start()
  redraw_metro = metro.init(function()
    -- v0.7: don't draw while the startup screen is up or the norns screen is
    -- asleep (its update is then a do-nothing function, and drawing into it
    -- anyway can overflow the screen queue: noiz virus v0.9.4 lesson)
    local asleep = screen.update_default and screen.update ~= screen.update_default
    if not SPL.active and not asleep then redraw() end
    for s = 1, NS do pluck_flash[s] = math.max(0, pluck_flash[s] - 0.1) end
    mirror_flash = math.max(0, mirror_flash - 0.05)
    drift_settle()
    grid_redraw()
    arc_redraw()
    if clock.get_tempo() ~= last_tempo then send_tempo_fx() end
    -- never sleep: keep resetting the norns screen timer (every ~10 s)
    wake_t = wake_t + 1
    if wake_t >= 150 then
      wake_t = 0
      if params:get("screen_wake") == 2 then screen.ping() end
    end
  end, 1 / 15)
  redraw_metro:start()
  SPL.start(function() redraw() end)
end

function key(n, z)
  if SPL.active then -- startup screen: any press derezzes it
    if z == 1 then SPL.skip() end
    if n == 1 then shift = false end
    return
  end
  if n == 1 then
    shift = (z == 1)
    -- v0.7.1: K3 already down, then K1: still an arc page turn
    if shift and k3_down and not k3_used then
      k3_used = true
      arc_next_page()
    end
    return
  end
  -- v0.7.1: K3 acts on release, so a K1+K3 that lands K3-first
  -- (or lets go of K1 first) turns the arc page and never freezes
  if n == 3 then
    if z == 1 then
      k3_down = true
      k3_used = false
      k3_id = k3_id + 1
      if shift then
        k3_used = true
        arc_next_page()
      else
        -- v0.8: held long enough (and no K1): drift on/off
        local id = k3_id
        clock.run(function()
          clock.sleep(HOLD_TIME)
          if k3_down and k3_id == id and not k3_used and not shift then
            k3_used = true
            drift_toggle()
          end
        end)
      end
      return
    end
    if not k3_down then return end
    k3_down = false
    if k3_used or shift then return end
  elseif z == 0 then
    return
  end
  if page == 1 then
    if n == 2 then
      if shift then pluck_all() else pluck_next() end
    elseif n == 3 then
      frozen = not frozen
      engine.freeze(frozen and 1 or 0)
    end
  else
    if n == 2 then
      if shift then
        target = (target + 1) % (NS + 1)
        sync_cursor()
      else
        go(1)
      end
    elseif n == 3 then mirror() end
  end
end

function enc(n, d)
  if SPL.active then SPL.skip() return end
  if n == 1 then
    page = util.clamp(page + d, 1, 2)
  elseif page == 1 then
    if n == 2 then params:delta("tangle", d)
    elseif n == 3 then params:delta("ring", d) end
  else
    if n == 2 then cur_x = util.clamp(cur_x + d, 2, 126)
    elseif n == 3 then cur_y = util.clamp(cur_y - d, 12, 62) end
    local i = nearest(cur_x, cur_y)
    local fs = focus_string()
    if fs == nil or i ~= sw[fs] then
      roaming = true
      go(i)
      roaming = false
    end
  end
end

-- v0.8.1: the bottom row. text left and right, and in the gap between
-- them the four arc pages (when an arc is there, the one you're on lit)
-- and a small wave while drift is on. Too tight: the short texts.
local ICONS = {
  { ".###.", "#...#", "#.#.#", "#...#", ".###." },  -- worlds
  { ".....", ".#...", "#.#.#", "...#.", "....." },  -- voice
  { "..#..", "..#.#", "#.#.#", "#.#.#", "#.#.#" },  -- levels
  { "#####", "#...#", "#.#.#", "#...#", "#####" },  -- space
}
-- v0.9.3: drift = noiz SPIKE's S&H staircase, four staggered 2 x 2
-- squares (x, y within the 8 x 5 box); one lights up and hops at random.
local DRIFT_DOTS = { { 0, 1 }, { 2, 3 }, { 4, 0 }, { 6, 2 } }
local drift_lit, drift_next = 1, 0

local function draw_icon(bits, x, y, lvl)
  screen.level(lvl)
  for r = 1, 5 do
    local row = bits[r]
    for c = 1, 5 do
      if row:sub(c, c) == "#" then screen.pixel(x + c - 1, y + r - 1) end
    end
  end
  screen.fill()
end

local function has_arc()
  return ar ~= nil and ar.device ~= nil
end

-- v0.8.2: a fixed layout (v0.8.1 measured the text, and the changing
-- digits made the labels and icons jump). Texts sit in the corners, the
-- four arc icons always in the middle (x 51-76), the drift icon just right
-- of them, or in the middle on its own when there's no arc.
local function bottom_row(lvl, l, r)
  screen.level(lvl)
  if l ~= "" then
    screen.move(1, 63)
    screen.text(l)
  end
  if r ~= "" then
    screen.move(127, 63)
    screen.text_right(r)
  end
  local y = 58
  local a = has_arc()
  if a then
    for k = 1, 4 do draw_icon(ICONS[k], 51 + (k - 1) * 7, y, k == arc_page and 15 or 2) end
  end
  if drift_on() then
    local now = util.time()
    if now >= drift_next then
      drift_lit = (drift_lit + math.random(3) - 1) % 4 + 1  -- never the same one twice
      drift_next = now + 0.2 + math.random() * 0.4
    end
    local x0 = a and 80 or 60
    for i, d in ipairs(DRIFT_DOTS) do
      screen.level(i == drift_lit and 15 or 3)
      for dx = 0, 1 do
        for dy = 0, 1 do screen.pixel(x0 + d[1] + dx, y + d[2] + dy) end
      end
      screen.fill()
    end
  end
end

-- short numbers for the bottom row: tangle +.25 / -1, ring 1.0x
local function tangle_text(t)
  local sign = t < 0 and "-" or "+"
  local a = math.abs(t)
  if a >= 0.995 then return "tangle " .. sign .. "1" end
  return "tangle " .. sign .. string.format("%.2f", a):sub(2)
end

-- STRINGS page: three tangled closed strings, shaded by depth
local function draw_one(s, cr, sr)
  local px, py, pz = {}, {}, {}
  local maxr = 0.001
  local cs = vis_coeffs[s]
  for q = 0, SEG do
    local th = q / SEG * TAU
    local v1, v2, v3 = 0, 0, 0
    for k = 1, 8 do
      local a = vis_amps[s][k]
      if a > 0.005 then
        local ck = cs[k]
        local c = ck[1]
        local ph = c.p + c.dir * k * phase[s]
        v1 = v1 + a * (c.ca * math.cos(k * th + ph) + c.sa * math.sin(k * th - ph * 0.5))
        c = ck[2]
        ph = c.p + c.dir * k * phase[s]
        v2 = v2 + a * (c.ca * math.cos(k * th + ph) + c.sa * math.sin(k * th - ph * 0.5))
        c = ck[3]
        ph = c.p + c.dir * k * phase[s]
        v3 = v3 + a * (c.ca * math.cos(k * th + ph) + c.sa * math.sin(k * th - ph * 0.5))
      end
    end
    local X = v1 * cr + v3 * sr
    local Z = -v1 * sr + v3 * cr
    px[q], py[q], pz[q] = X, v2, Z
    maxr = math.max(maxr, math.abs(X), math.abs(v2), math.abs(Z))
  end

  -- v0.9.1: level and brightness LFOs dim and brighten the loop
  local lvl = util.clamp(params:get("s" .. s .. "_level") + mod(s, 5) * 0.5, 0, 1)
  local dim = (0.25 + 0.75 * lvl) * util.clamp(1 + mod(s, 2) * 0.4, 0.5, 1.4)
  local breathe = 1 + util.clamp(amp_level[s] * 3, 0, 0.3) + pluck_flash[s] * 0.12
  local sc = 14 / maxr * breathe
  local cx = STRING_X[s]
  for q = 0, SEG - 1 do
    local z = (pz[q] + pz[q + 1]) * 0.5 / maxr
    local l = (9 - z * 6 + pluck_flash[s] * 4) * dim
    screen.level(util.clamp(math.floor(l + 0.5), 1, 15))
    screen.move(cx + px[q] * sc, 35 - py[q] * sc)
    screen.line(cx + px[q + 1] * sc, 35 - py[q + 1] * sc)
    screen.stroke()
  end
end

local function short_name(i)
  local n = worlds[i].name:gsub("^mirror ", "~")
  return n:sub(1, 8)
end

local function draw_strings()
  for s = 1, NS do
    for k = 1, 8 do
      vis_amps[s][k] = vis_amps[s][k] + (voices[s].amps[k] - vis_amps[s][k]) * 0.15
    end
    -- v0.9.1: a tangle LFO speeds and slows the shimmer
    if not frozen then phase[s] = phase[s] + 0.01 + util.clamp(live_warp(s) + mod(s, 4), 0, 1.5) * 0.05 end
    for k = 1, 8 do
      for ax = 1, 3 do
        local v, c = vis_coeffs[s][k][ax], coeffs[s][k][ax]
        v.ca = v.ca + (c.ca - v.ca) * 0.1
        v.sa = v.sa + (c.sa - v.sa) * 0.1
        v.p = v.p + (c.p - v.p) * 0.1
        v.dir = c.dir
      end
    end
  end
  spin = spin + 0.02

  screen.line_width(1)
  for s = 1, NS do
    local a = spin + s * 2.1
    draw_one(s, math.cos(a), math.sin(a))
  end

  if not split() then
    screen.level(4)
    screen.move(1, 7)
    screen.text(worlds[sw[1]].name)
  elseif not frozen then
    -- worlds apart: each string's world above it
    for s = 1, NS do
      screen.level(4)
      screen.move(STRING_X[s], 7)
      screen.text_center(short_name(sw[s]))
    end
  end
  if frozen then
    screen.level(15)
    screen.move(127, 7)
    screen.text_right("FROZEN")
  end
  local t, rg = params:get("tangle"), params:get("ring")
  bottom_row(3, tangle_text(t), string.format("ring %.1fx", rg))
end

-- MAP page: the shield of worlds
local function draw_map()
  screen.level(1)
  for y = 12, 62, 3 do screen.pixel(63, y) end
  screen.fill()

  screen.level(6)
  for _, w in ipairs(worlds) do screen.pixel(math.floor(w.x), math.floor(w.y)) end
  screen.fill()

  screen.level(3)
  screen.move(cur_x - 2, cur_y) screen.line(cur_x + 3, cur_y) screen.stroke()
  screen.move(cur_x, cur_y - 2) screen.line(cur_x, cur_y + 3) screen.stroke()

  -- each string's world: a box, with the numbers of the strings on it
  -- (the target's bright, the others dim)
  local on = {}
  for s = 1, NS do
    local i = sw[s]
    on[i] = on[i] or { label = "", lit = false }
    on[i].label = on[i].label .. s
    if target == 0 or target == s then on[i].lit = true end
  end
  for i, o in pairs(on) do
    local w = worlds[i]
    local wx, wy = math.floor(w.x), math.floor(w.y)
    screen.level(o.lit and 15 or 5)
    screen.rect(wx - 2, wy - 2, 5, 5)
    screen.stroke()
    if split() or target ~= 0 then
      if wx > 112 then
        screen.move(wx - 4, wy + 3)
        screen.text_right(o.label)
      else
        screen.move(wx + 5, wy + 3)
        screen.text(o.label)
      end
    end
  end

  local fs = focus_string()
  screen.level(15)
  screen.move(1, 7)
  if fs then
    local w = worlds[sw[fs]]
    screen.text(w.name)
    local a, b = "h11 " .. w.h11, "h21 " .. w.h21
    bottom_row(4, a, b)
  else
    screen.text("worlds apart")
    bottom_row(4, "", "")
  end
  if mirror_flash > 0 then
    screen.level(math.floor(mirror_flash * 15))
    screen.move(127, 7)
    screen.text_right("mirror")
  else
    screen.level(4)
    screen.move(127, 7)
    screen.text_right(TARGET_NAMES[target])
  end
end

-- v0.9.5: after an update the old engine keeps running until SYSTEM > RESTART
local function engine_outdated()
  return engine.commands ~= nil and engine.commands["sampBal"] == nil
end

function redraw()
  if SPL.active then SPL.redraw() return end
  screen.clear()
  screen.aa(0)
  if engine_outdated() then
    screen.level(15)
    screen.move(64, 26)
    screen.text_center("engine out of date")
    screen.level(6)
    screen.move(64, 40)
    screen.text_center("SYSTEM > RESTART needed")
    screen.update()
    return
  end
  if page == 1 then draw_strings() else draw_map() end
  if arc_note > 0 then
    screen.level(0)
    screen.rect(16, 24, 96, 15)
    screen.fill()
    screen.level(math.max(1, math.floor(arc_note * 15)))
    screen.rect(16.5, 24.5, 95, 14)
    screen.stroke()
    screen.move(64, 34)
    screen.text_center(note_text)
    arc_note = math.max(0, arc_note - 0.025)
  end
  screen.update()
end

function cleanup()
  SPL.stop()
  if redraw_metro then redraw_metro:stop() end
  if lfo_metro then lfo_metro:stop() end
  for s = 1, NS do if amp_polls[s] then amp_polls[s]:stop() end end
  -- leave the grid dark when the script is cleared
  if g then
    g:all(0)
    g:refresh()
  end
  if ar then
    ar:all(0)
    ar:refresh()
  end
  -- give the norns monitor back its LEVELS setting
  audio.level_monitor(util.dbamp(norns.state.mix.monitor))
end
