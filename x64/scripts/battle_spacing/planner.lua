-- Decides who should move where, so that fighters on one side do not stand on one spot. Never touches the game.
-- Those who run in anyway drift sideways a little, around their target and never away from it, so that they arrive apart.
-- Everyone else walks, see footwork.lua. The leader only ever steps back, to shoot or to cast, and never while the player
-- moves them.
local standoff = require("battle_spacing.standoff")
local footwork = require("battle_spacing.footwork")
local M = {}
M.__index = M

M.GAP = 1.2             -- metres to keep between two bodies on the same side
M.GAP_WALKING = 3       -- the same for someone still on their way, so that they arrive apart
M.WALKING = 2.4         -- metres per second of that drift at most
M.SMOOTH = 0.5          -- share of the way to the new speed per plan
M.TOO_BIG = 1.5         -- a body with a larger radius is never moved
M.BACK_FIRST, M.BACK_LATE = 1.5, 2.5  -- metres someone who fights up close drops back between blows, early and late in a fight
M.LATE = 45             -- seconds
M.OVER = 5              -- seconds without anyone attacking after which the next fight starts anew
M.HANDS_OFF = 0.7       -- seconds since the player last moved the leader before they step back
M.SETTLED = 0.1         -- a wish smaller than this share of the full speed is left alone

local ATTACK = 150
local WALKS_FROM = 1.0  -- metres per second

function M.new(options)
  return setmetatable({ enemies = not options or options.enemies ~= false,
                        leader = not options or options.leader ~= false, sinceSteered = M.HANDS_OFF,
                        melee = not options or options.melee ~= false, fight = 0, quiet = 0, known = {}, standoff = standoff.new(), footwork = footwork.new() }, M)
end

function M:forget() self.known, self.sinceSteered, self.fight, self.quiet = {}, M.HANDS_OFF, 0, 0; self.standoff:forget(); self.footwork:forget() end

local function flat(a, b)
  local x, z = a.x - b.x, a.z - b.z
  return x, z, math.sqrt(x * x + z * z)
end

-- How far apart two should be. On a small circle around a target there may be less room than GAP asks for.
local function wanted(a, b, circle, sharing, gap)
  local least = a.radius + b.radius
  local room = 2 * circle * math.sin(math.pi / math.max(sharing, 2)) * 0.9
  return math.max(least, math.min(least + gap, room))
end

-- Where along the circle around the target this one wants to go: -1 to 1, or 0 to stay.
local function pull(a, target, list, sharing, gap)
  local rx, rz, circle = flat(a, target)
  if circle < 0.1 then return 0, 0, 0 end
  rx, rz = rx / circle, rz / circle
  local tx, tz, sum = -rz, rx, 0
  for _, b in ipairs(list) do
    if b ~= a and b ~= target and b.side == a.side and b.radius then
      local x, z, apart = flat(a, b)
      local want = wanted(a, b, circle, sharing, gap)
      if apart < want then
        local along = apart > 0.01 and (x * tx + z * tz) / apart or 0
        -- One right behind the other: both leave to their own side.
        if math.abs(along) < 0.2 then
          along = a.id < b.id and 0.2 or -0.2
          -- Both see the same side only if they are on the same side of the target.
          local bx, bz = b.x - target.x, b.z - target.z
          if bx * rx + bz * rz < 0 then along = 0 end
        end
        sum = sum + (along > 0 and 1 or -1) * (1 - apart / want)
      end
    end
  end
  return math.max(-1, math.min(1, 2 * sum)), tx, tz
end

-- The stick always wins: a leader who is moved neither steps back nor waits with a shot.
function M:leads(a, dt)
  self.sinceSteered = a.steered and 0 or self.sinceSteered + dt
  local free = self.leader and self.sinceSteered >= M.HANDS_OFF
  if not free then self.standoff:forget(a.id); self.footwork:forget(a.id) end
  return free
end

-- How far to drop back between two blows. Whoever the target is after stands firm: it would only follow them.
function M:backFor(a, target)
  if not self.melee or a.ranged ~= false or a.action ~= ATTACK or target.target == a.id then return nil end
  return M.BACK_FIRST + (M.BACK_LATE - M.BACK_FIRST) * math.min(self.fight / M.LATE, 1)
end

-- list: what the observer read, dt: seconds since the last plan. Returns
--   { { body, x, z } }: drifts, in metres per second,
--   { { id, charge } }: attacks to hold at that charge,
--   { { id, x, y, z, why } }: places to walk to.
function M:plan(list, dt)
  list = list or {}
  local byId, sharing, sides = {}, {}, { party = {}, enemy = {} }
  local moves, holds, walks, known = {}, {}, {}, {}
  for _, a in ipairs(list) do byId[a.id] = a; table.insert(sides[a.side], a) end
  for _, a in ipairs(list) do
    local target = a.target and byId[a.target]
    if target and target.side ~= a.side then sharing[target.id] = (sharing[target.id] or 0) + 1 end
  end
  self.quiet = next(sharing) and 0 or self.quiet + dt
  self.fight = self.quiet < M.OVER and self.fight + dt or 0
  for _, a in ipairs(list) do
    local before = self.known[a.id]
    local now = { x = a.x, z = a.z, vx = 0, vz = 0 }
    known[a.id] = now
    local target = a.target and byId[a.target] or nil
    local free = not a.leader or self:leads(a, dt)
    local may = target and a.body and free and not a.fixed and a.radius <= M.TOO_BIG
                and (a.side == "party" or self.enemies)
    if may then
      local foe = target.side ~= a.side
      local ox, oz = before and before.vx or 0, before and before.vz or 0
      local onWay = false
      if before and dt > 0 then
        local x, z = (a.x - before.x) / dt - ox, (a.z - before.z) / dt - oz
        onWay = math.sqrt(x * x + z * z) > WALKS_FROM
      end
      local far, charge, way, tx, tz = nil, nil, 0, 0, 0
      if foe then
        local _, _, apart = flat(a, target)
        far, charge = self.standoff:check(a, target, apart - a.radius - (target.radius or 0), dt)
        if far then far = far + a.radius + (target.radius or 0) end
        if not a.leader then way, tx, tz = pull(a, target, list, sharing[target.id], onWay and M.GAP_WALKING or M.GAP) end
        if math.abs(way) < M.SETTLED then way = 0 end
      end
      local goal, why, cornered = self.footwork:step(a, target, sides[a.side == "party" and "enemy" or "party"],
                                                     { ranged = far, back = foe and self:backFor(a, target) or nil, room = not onWay and way or 0 }, dt)
      if goal then walks[#walks + 1] = { id = a.id, x = goal.x, y = goal.y, z = goal.z, why = why } end
      if charge and not cornered then holds[#holds + 1] = { id = a.id, charge = charge } end
      if goal or not onWay then way = 0 end
      now.vx, now.vz = ox + (way * M.WALKING * tx - ox) * M.SMOOTH, oz + (way * M.WALKING * tz - oz) * M.SMOOTH
      if way == 0 and (goal or math.sqrt(now.vx ^ 2 + now.vz ^ 2) < 0.1) then now.vx, now.vz = 0, 0 end
      if now.vx ~= 0 or now.vz ~= 0 then moves[#moves + 1] = { body = a.body, x = now.vx, z = now.vz } end
    end
  end
  self.known = known
  return moves, holds, walks
end

return M
