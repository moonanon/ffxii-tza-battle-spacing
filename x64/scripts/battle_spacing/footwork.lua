-- Decides who walks where while their action charges, which is when the game walks people into range by itself.
-- They really walk: the game finds the way, and does not start if the place cannot be reached.
-- Four reasons, the first that applies: a ranged weapon too near its target, a spell with an enemy close by, a wait for
-- the next blow that is long enough to drop back and return, and too little room next to someone on the same side.
local M = {}
M.__index = M

M.SPELLS = 80                -- actions 0 to this are magicks
M.THREAT, M.SPELL_ROOM = 2.2, 3.8 -- metres between bodies: an enemy this near makes a caster step back, this far
M.IN_RANGE = 0.8             -- share of a spell's range a caster stays within
M.MOST = { ranged = 4.5, spell = 3.5, wait = 3 }  -- metres walked in one go, or they run on and on from a target that follows
M.FOLLOWED = 5               -- seconds they then stand their ground
M.CROWDED = 0.35             -- how much someone must want room before they walk for it
M.STEP = 1.4                 -- metres of such a walk
M.REST = 2.5                 -- seconds until the next one
M.PACE = 1.8                 -- metres per second they are taken to walk, on the slow side, so that they are back in time
M.SPARE = 0.5                -- seconds to be back before the blow
M.LEAST_WAIT = 2.4           -- seconds; for less they stay where they are, or quick fighters would pace
M.TURN_IN = 0.6              -- metres they come in again at once, which turns them to face the target while they wait
M.FAN = 25                   -- degrees they drift to the side with more room on the way back
M.THERE = 0.5                -- metres from the goal that count as there
M.STUCK = 0.6                -- seconds without getting anywhere, after which another way is tried
M.CORNERED = 10            -- seconds someone who found no way out does not look for one again
M.NO_WAY = 0.35              -- the same before the first step: the game does not start towards a place it finds no way to
M.DETOURS = { { 0, 1 }, { 60, 0.8 }, { -60, 0.8 }, { 0, 0.5 }, { 100, 0.6 }, { -100, 0.6 } }  -- degrees round, share of the way

local CHARGING, LONGEST = 4, 5

function M.new() return setmetatable({ known = {} }, M) end

-- One of them, or everyone.
function M:forget(id) if id then self.known[id] = nil else self.known = {} end end

local function flat(a, b)
  local x, z = a.x - b.x, a.z - b.z
  return x, z, math.sqrt(x * x + z * z)
end

local function gap(a, b) local _, _, d = flat(a, b); return d - (a.radius or 0) - (b.radius or 0) end

local function bearing(a, from)
  local x, z = flat(a, from)
  return x * x + z * z < 0.01 and 0 or math.atan(x, z)
end

-- A place `far` metres from `from`, on a's side of it or towards `heading`, `turn` degrees round.
local function awayFrom(a, from, far, turn, heading)
  local way = (heading or bearing(a, from)) + math.rad(turn)
  return { x = from.x + far * math.sin(way), y = a.y, z = from.z + far * math.cos(way) }
end

-- Seconds until the action is charged, or nil while that is not known.
local function secondsLeft(own, a, dt)
  local before = own.charge
  own.charge = a.charge
  if before and dt > 0 and a.charge and a.charge > before then own.rate = (a.charge - before) / dt end
  if not own.rate or not a.charge or (a.full or 0) <= 0 then return nil end
  return (a.full - a.charge) / own.rate
end

-- Drops back from the target and stays there until it is time to go in. They are walked in too: the game would let them strike from afar.
function M:dropBack(own, a, target, wants, stride, dt)
  local left = secondsLeft(own, a, dt)
  local _, _, now = flat(a, target)
  local walk = own.walk
  if not walk then
    if own.waited or not left or left < M.LEAST_WAIT or not wants.back then return nil end
    local far = math.min((left - M.SPARE) * M.PACE / 2, wants.back)
    if now > (a.far or 0) then return nil end
    walk = { why = "wait", ring = math.min(now, a.middle or now), far = now + far, still = 0, x = a.x, z = a.z, turn = -M.FAN * (wants.room or 0) }
    walk.goal = awayFrom(a, target, walk.far, walk.turn)
    own.walk = walk
  end
  local _, _, moved = flat(a, walk)
  if moved > 0.3 then walk.x, walk.z, walk.still = a.x, a.z, 0 else walk.still = walk.still + dt end
  if walk.goingIn then
    if now <= walk.ring + M.THERE or walk.still >= M.STUCK then own.walk = nil; return nil end
    return awayFrom(a, target, walk.ring, 0), walk.why
  end
  walk.path = (walk.path or 0) + stride
  local blocked = not walk.there and (walk.still >= M.STUCK or walk.path >= M.MOST.wait)
  if not left or not wants.back or blocked or left <= math.max(now - walk.ring, 0) / M.PACE + M.SPARE then
    own.waited, walk.goingIn, walk.still = true, true, 0
    return awayFrom(a, target, walk.ring, 0), walk.why
  end
  local _, _, off = flat(walk.goal, a)
  if off <= M.THERE and not walk.there then
    walk.there, walk.goal = true, awayFrom(a, target, now - M.TURN_IN, 0)
  end
  return walk.goal, walk.why
end

local function goalFor(walk, a, target)
  local turn, share = table.unpack(M.DETOURS[walk.detour])
  local function far(from)
    local _, _, now = flat(a, from)
    if not walk.began then walk.began, walk.heading = now, turn ~= 0 and bearing(a, from) or nil end
    return math.max(walk.began + (walk.far - walk.began) * share, share == 1 and now or 0)
  end
  if walk.why == "ranged" then
    local d = far(target)
    return awayFrom(a, target, share == 1 and walk.far or d, turn, walk.heading)
  end
  if walk.why == "spell" then
    local d = far(walk.from)
    local goal = awayFrom(a, walk.from, d, turn, walk.heading)
    local x, z, d = flat(goal, target)
    local most = (a.far or 0) * M.IN_RANGE
    if target.id ~= a.id and most > 0 and d > most then goal.x, goal.z = target.x + x * most / d, target.z + z * most / d end
    return goal
  end
  return walk.goal
end

-- target: who the action is aimed at. foes: the living on the other side. wants = { ranged = how far to get from the
-- target or nil, back = how far to drop back at most while waiting for the next blow or nil,
-- room = -1 to 1, which way round the target there is more room }.
-- Returns the place to walk to, why, and whether they gave up getting there.
function M:step(a, target, foes, wants, dt)
  local own = self.known[a.id] or { rest = 0 }
  self.known[a.id] = own
  own.rest = math.max(own.rest - dt, 0)
  local stride = own.x and math.sqrt((a.x - own.x) ^ 2 + (a.z - own.z) ^ 2) or 0  -- metres since the last call
  own.x, own.z = a.x, a.z
  if own.failed then own.failed = own.failed > dt and own.failed - dt or nil end
  if a.state ~= CHARGING or not target then
    own.walk, own.waited, own.charge, own.rate = nil, nil, nil, nil
    return nil
  end
  if own.walk and own.walk.why == "wait" or wants.back and not own.walk then
    local goal, why = self:dropBack(own, a, target, wants, stride, dt)
    if goal then return goal, why end
  end

  if own.walk and own.walk.why ~= "ranged" and wants.ranged then own.walk = nil end
  if own.walk and own.walk.why == "ranged" and not wants.ranged then own.walk = nil end
  if not own.walk and not own.failed and own.rest == 0 then
    local walk
    if wants.ranged then
      walk = { why = "ranged", far = wants.ranged }
    elseif a.action <= M.SPELLS then
      local near, nearest
      for _, foe in ipairs(foes) do local d = gap(a, foe); if not nearest or d < nearest then near, nearest = foe, d end end
      if near and nearest < M.THREAT then
        walk = { why = "spell", from = { x = near.x, z = near.z }, far = M.SPELL_ROOM + (a.radius or 0) + (near.radius or 0) }
      end
    elseif math.abs(wants.room or 0) >= M.CROWDED then
      local _, _, circle = flat(a, target)
      local turn = math.deg(M.STEP / math.max(circle, 1)) * (wants.room > 0 and -1 or 1)
      walk = { why = "room", goal = awayFrom(a, target, circle, turn) }
    end
    if walk then walk.age, walk.still, walk.detour, walk.x, walk.z = 0, 0, 1, a.x, a.z; own.walk = walk end
  end

  local walk = own.walk
  if not walk then return nil, nil, own.failed ~= nil end
  walk.age, walk.path = walk.age + dt, (walk.path or 0) + stride
  local goal = goalFor(walk, a, target)
  local _, _, left = flat(goal, a)
  if left <= M.THERE or walk.age > LONGEST then
    own.walk, own.rest = nil, M.REST
    if walk.why == "ranged" and walk.detour > 1 then own.failed = M.CORNERED end  -- as far as they can get
    return nil, nil, own.failed ~= nil
  end
  if walk.path >= (M.MOST[walk.why] or math.huge) then
    own.walk, own.rest = nil, M.FOLLOWED
    return nil, nil, false
  end
  local _, _, moved = flat(a, walk)
  if moved > 0.15 then walk.x, walk.z, walk.still, walk.off = a.x, a.z, 0, true else walk.still = walk.still + dt end
  if walk.still >= (walk.off and M.STUCK or M.NO_WAY) then
    walk.still, walk.off, walk.began, walk.heading, walk.detour = 0, nil, nil, nil, walk.detour + 1
    if walk.why == "room" or walk.detour > #M.DETOURS then
      own.walk, own.rest, own.failed = nil, M.REST, walk.why == "ranged" and M.CORNERED or nil
      return nil, nil, own.failed ~= nil
    end
    goal = goalFor(walk, a, target)
  end
  return goal, walk.why
end

return M
