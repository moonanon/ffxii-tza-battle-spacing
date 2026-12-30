local MOVE_ENEMIES = true  -- false: only your own party spreads out
local MOVE_LEADER = true   -- false: the leader never steps back by themselves
local MELEE_BACK = true    -- false: those who fight up close stay there between blows
local RECORD = false       -- write where everyone stands in a fight to x64/scripts/config/BattleSpacing.csv

local addresses = require("battle_spacing.addresses")
local observer = require("battle_spacing.observer")
local planner = require("battle_spacing.planner")
local pushPort = require("battle_spacing.push_port")
local recorder = require("battle_spacing.recorder")

local PLAN_SECONDS, MOST_LINES = 0.1, 200000

local function log(text) print("Battle Spacing: " .. text) end

if not (checkMinVersion and checkMinVersion(1, 9, 8)) then
  log("LUA Loader 1.9.8 or higher is required.")
  return
end

local game, spread, port = observer.new(memory, addresses), planner.new({ enemies = MOVE_ENEMIES, leader = MOVE_LEADER, melee = MELEE_BACK }), pushPort.new(memory, addresses)
if not game:isKnownGame() then log("not started: unknown version of the game."); return end
local installed, reason = port:install()
if not installed then log("not started: " .. reason .. "."); return end

local record, file, written = recorder.new(), nil, 0
if RECORD then
  file, reason = io.open(config.path .. "/BattleSpacing.csv", "w")
  if file then file:write(recorder.HEADER, "\n") else log("no recording: " .. tostring(reason)) end
end

local function write(lines)
  if not file or #lines == 0 then return end
  file:write(table.concat(lines, "\n"), "\n"); file:flush()
  written = written + #lines
  if written >= MOST_LINES then file:close(); file = nil; log("the recording is long enough") end
end

local previous, stopped
local waited, moves, holds, walks, moving, holding, walking = 0, {}, {}, {}, false, false, {}

local function frame(dt)
  if game:isPaused() then port:send({}, 0); return end
  waited = waited + dt
  if waited >= PLAN_SECONDS then
    local list = game:sample()
    if list then moves, holds, walks = spread:plan(list, waited) else spread:forget(); moves, holds, walks = {}, {}, {} end
    port:walk(walks)
    local now = {}
    for _, walk in ipairs(walks) do
      now[walk.id] = walk.why
      if walking[walk.id] ~= walk.why then log(string.format("%X walks: %s", walk.id, walk.why)) end
    end
    walking = now
    write(record:lines(list, waited, moves, holds, walks))
    waited = 0
    if (#moves > 0) ~= moving then moving = #moves > 0; log(moving and "spreading out" or "everyone has room") end
    if (#holds > 0) ~= holding then holding = #holds > 0; log(holding and "too close to shoot" or "free to shoot") end
  end
  port:send(moves, dt)
  port:hold(holds)
end

event.registerEventAsync("onFlip", function()
  if stopped then return end
  local now = event.getClock()
  local dt = previous and math.min((now - previous) / 1e6, 0.1) or 0
  previous = now
  local ok, err = pcall(frame, dt)
  if not ok then stopped = true; log("stopped: " .. tostring(err)); pcall(function() port:send({}, 0); port:walk({}) end) end
end)

event.registerEventAsync("onMapJump", function() spread:forget(); moves, holds, walks = {}, {}, {}; port:walk(walks) end)

log("started")
