-- usage (from the repo root): lua tests/run.lua
package.path = "x64/scripts/?.lua;tests/?.lua;" .. package.path
local at = require("battle_spacing.addresses")
local observer = require("battle_spacing.observer")
local planner = require("battle_spacing.planner")
local pushPort = require("battle_spacing.push_port")
local recorder = require("battle_spacing.recorder")
local fake = require("fake_memory")

local passed, failed = 0, 0
local function test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then passed = passed + 1 else failed = failed + 1; print("FAIL " .. name .. "\n" .. err) end
end
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end

-- Vaan leads with a bow, Fran follows, one enemy targets Vaan.
local POOL, UNITS, POSES, ENEMY = 0x30000000, 0x31000000, 0x32000000, 0x33000000
local function scene()
  local m, s, a, u, h, w = fake.new(), at.save, at.actors, at.unit, at.handles, at.weapons
  m:putBytes(at.signature.address, at.signature.bytes)
  m:putU8(at.state.gameState, 2); m:putU32(at.state.mapLoadState, 1)
  m:putU64(s.pointer, s.party); m:putU32(s.party, s.marker)
  for i, id in ipairs({ 0, 2, 0xFF, 0xFF }) do m:putU16(s.party + s.slots + 2 * (i - 1), id) end
  m:putU64(a.poolPointer, POOL); m:putS32(a.count, 3)
  local list = 0x34000000
  m:putU8(h.gate, 0x10); m:putU64(h.manager, 1); m:putU64(h.manager + 8, list)
  m:putU8(h.manager + 0x10, 1); m:putS32(h.manager + 0x20, 3); m:putS32(list, 3)
  local records = { s.party + s.records, s.party + s.records + 2 * s.recordSize, ENEMY }
  for i = 0, 2 do
    local actor, unit, pos = POOL + i * a.stride, UNITS + i * 0x200, POSES + i * 0x100
    m:putU8(actor, 0x10); m:putU64(actor + a.unit, unit); m:putU64(actor + a.record, records[i + 1])
    m:putS32(records[i + 1] + a.recordHp, 100)
    m:putU8(unit + u.kind, 3 << 5); m:putU16(unit + u.generation, 7)
    m:putU64(unit + u.actor, actor); m:putU64(unit + u.position, pos); m:putU64(list + 8 + 8 * i, unit)
    m:putFloat(pos, ({ 0, 2, 5 })[i + 1])
  end
  m:putU8(ENEMY + a.recordSide, 1); m:putU32(POOL + 2 * a.stride + a.targetHandle, 7 << 20)
  m:putFloat(POOL + a.close, 6); m:putFloat(POOL + a.middle, 8); m:putFloat(POOL + a.far, 10)
  m:putU64(w.descriptor, 0x3A000000); m:putU16(0x3A000000 + w.count, 557); m:putU16(0x3A000000 + w.stride, w.rowSize)
  m:putU32(0x3A000000 + w.rows, 0x3B000000)
  local row = 0x3B000000 + 3 * w.rowSize
  m:putU8(row + w.category, 7); m:putU8(row + w.reach, 100); m:putU8(row + w.distance, 2)
  m:putU16(records[1] + a.recordWeapon, 0x1003)
  return m
end
local function watch(m) return observer.new((m:api()), at) end

test("observer: reads everyone in the battle", function()
  local list = watch(scene()):sample()
  eq(#list, 3)
  eq(list[1].leader, true); eq(list[1].side, "party"); eq(list[1].ranged, true); eq(list[1].reach, 10); eq(list[1].middle, 8)
  eq(list[2].leader, nil); eq(list[2].ranged, nil)
  eq(list[3].side, "enemy"); eq(list[3].target, POOL); eq(list[3].x, 5)
end)

test("observer: leaves out the fallen and those not in battle, and reads nothing while loading", function()
  local m = scene(); m:putS32(ENEMY + at.actors.recordHp, 0); m:putU8(POOL + at.actors.stride, 0)
  eq(#watch(m):sample(), 1)
  m = scene(); m:putU32(at.state.mapLoadState, 0); eq(watch(m):sample(), nil)
  m = scene(); m:putU32(at.save.party, 0); eq(watch(m):sample(), nil)
end)

test("observer: refuses another version of the game", function()
  local m = scene(); eq(watch(m):isKnownGame(), true)
  m:putU8(at.signature.address, 0); eq(watch(m):isKnownGame(), false)
end)

test("observer: never writes", function()
  local api = scene():api()
  for name in pairs(api) do if name:find("^write") or name == "assemble" then api[name] = function() error("wrote to the game") end end end
  assert(observer.new(api, at):sample())
end)

test("recorder: writes a full line for each in a fight, and stops shortly after it", function()
  local m = scene(); local w, r = watch(m), recorder.new()
  local lines = r:lines(w:sample(), 0.1)
  eq(#lines, 3)
  local _, columns = recorder.HEADER:gsub(",", "")
  for _, line in ipairs(lines) do local _, n = line:gsub(",", ""); eq(n, columns) end
  assert(lines[3]:find(",5.00,", 1, true), lines[3])
  m:putU32(POOL + 2 * at.actors.stride + at.actors.targetHandle, 0)
  eq(#r:lines(w:sample(), 1), 3); eq(#r:lines(w:sample(), 2.5), 0); eq(#r:lines(nil, 0.1), 0)
end)

test("observer: finds the body, and leaves out one that does not count", function()
  local m, u, b = scene(), at.unit, at.bodies
  local function give(i, number, solid, weight)
    local model, body = 0x35000000 + i * 0x200, b.pool + number * b.stride
    m:putU64(UNITS + i * 0x200 + u.model, model); m:putU64(model + u.modelBody, body)
    m:putU8(body + b.solid, solid); m:putFloat(body + b.weight, weight); m:putFloat(body + b.width, 0.25); m:putFloat(body + b.depth, 0.5)
  end
  give(0, 4, 1, 1); give(1, 9, 1, -1); give(2, 5, 0, 1)
  local list = watch(m):sample()
  eq(list[1].body, 4); eq(list[1].radius, 0.5); eq(list[1].fixed, false)
  eq(list[2].body, 9); eq(list[2].fixed, true); eq(list[3].body, nil)
end)

-- Someone whose attack charges all the time. Goals are walked to at 4 m/s, drifts are added.
local function person(id, side, x, z, target, more)
  local p = { id = id, side = side, x = x, y = 0, z = z, target = target, body = id, radius = 0.4, state = 4, action = 150, charge = 0, full = 1000, far = 3 }
  for k, v in pairs(more or {}) do p[k] = v end
  return p
end
local function apart(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
local function find(list, id) for _, p in ipairs(list) do if p.id == id then return p end end end
local function apply(list, moves, walks, blocked)
  local moved = 0
  for _, move in ipairs(moves) do
    local p = find(list, move.body)
    p.x, p.z = p.x + move.x * 0.1, p.z + move.z * 0.1
    moved = moved + math.sqrt(move.x ^ 2 + move.z ^ 2)
  end
  for _, walk in ipairs(walks) do
    local p, d = find(list, walk.id), nil
    d = apart(p, walk)
    if d > 0.3 and not (blocked and blocked(walk)) then
      local step = math.min(0.4, d)
      p.x, p.z = p.x + (walk.x - p.x) * step / d, p.z + (walk.z - p.z) * step / d
      moved = moved + step * 10
    end
  end
  return moved
end
local function live(list, seconds, options)
  local plan, moved = planner.new(options), 0
  for _ = 1, seconds * 10 do
    local moves, _, walks = plan:plan(list, 0.1)
    moved = apply(list, moves, walks)
  end
  return moved
end

test("planner: a clump of enemies spreads around its target, keeps its distance, and comes to rest", function()
  local hero = person(1, "party", 0, 0, 2, { leader = true })
  local list = { hero }
  for i = 0, 3 do list[#list + 1] = person(2 + i, "enemy", 2, 0.05 * i, 1) end
  local before = {}
  for i = 2, 5 do before[i] = apart(list[i], hero) end
  local moved = live(list, 30)
  eq(hero.x, 0); eq(hero.z, 0)
  for i = 2, 5 do
    assert(math.abs(apart(list[i], hero) - before[i]) < 0.6, "distance to the target " .. apart(list[i], hero))
    for k = i + 1, 5 do assert(apart(list[i], list[k]) > 1.2, i .. " and " .. k .. ": " .. apart(list[i], list[k])) end
  end
  assert(moved < 0.05, "still moving at " .. moved)
end)

-- A bow user and what the bow's charge does: 2.5 s to fill, then the shot, as in the game.
local function archer(x, more)
  local p = { ranged = true, reach = 10, far = 11 }
  for k, v in pairs(more or {}) do p[k] = v end
  return person(2, "party", x, 0, 1, p)
end
local function duel(bow, seconds, blocked, follows)
  local list, plan, shots = { person(1, "enemy", 0, 0, 2, { leader = true }), bow }, planner.new(), {}
  for i = 1, seconds * 10 do
    local moves, holds, walks = plan:plan(list, 0.1)
    eq(#moves, 0)
    apply(list, {}, walks, blocked)
    if follows then local d = apart(list[1], bow); if d > 1.5 then list[1].x = bow.x - 1.5; list[1].z = bow.z end end
    bow.state, bow.charge = 4, bow.charge + 40
    for _, hold in ipairs(holds) do if hold.id == 2 then bow.charge = math.min(bow.charge, hold.charge) end end
    if bow.charge >= bow.full then
      shots[#shots + 1] = { time = i / 10, gap = apart(list[1], bow) - 0.8 }
      bow.charge, bow.state = 0, 9
    end
  end
  return shots
end

test("standoff: a bow user walks away, shoots only with room, and loses no time over it", function()
  local bow = archer(1.5)
  local shots = duel(bow, 15)
  assert(#shots >= 5, "shots " .. #shots)
  for _, shot in ipairs(shots) do assert(shot.gap >= 2.5, "shot at " .. shot.gap) end
  local gap = apart(bow, { x = 0, z = 0 }) - 0.8
  assert(gap > 3.5 and gap < 5, "stands at " .. gap)
end)

test("standoff: goes round a wall", function()
  local bow = archer(1.5)
  duel(bow, 10, function(goal) return goal.x > 4 end)
  assert(apart(bow, { x = 0, z = 0 }) > 3.6, "stands at " .. bow.x .. " " .. bow.z)
end)

test("standoff: with a wall close behind they still get away, and shoot before long", function()
  local bow = archer(1.5)
  local shots = duel(bow, 12, function(goal) return goal.x > 3.2 end)
  assert(apart(bow, { x = 0, z = 0 }) > 2.9, "stands at " .. bow.x .. " " .. bow.z)
  assert(shots[1].time < 5, "first at " .. shots[1].time); assert(#shots >= 3, "shots " .. #shots)
end)

test("standoff: a cornered one shoots soon, a followed one after waiting", function()
  local shots = duel(archer(1.5), 30, function() return true end)
  assert(shots[1].time <= 5, "first at " .. shots[1].time); assert(#shots >= 6, "shots " .. #shots)
  shots = duel(archer(1.5), 20, nil, true)
  assert(shots[1].time > 4 and shots[1].time < 6, "first at " .. shots[1].time)
end)

-- Metres walked in one go away from an enemy who stays right behind.
local function chased(who, seconds)
  local foe, plan, now, most = person(1, "enemy", 0, 0, 3), planner.new(), 0, 0
  local list = { foe, who, person(3, "party", -3, 0, 1) }
  for _ = 1, seconds * 10 do
    local x, z = who.x, who.z
    local _, _, walks = plan:plan(list, 0.1)
    local mine = {}
    for _, walk in ipairs(walks) do if walk.id == 2 then mine[1] = walk end end
    apply(list, {}, mine)
    now = #mine > 0 and now + math.sqrt((who.x - x) ^ 2 + (who.z - z) ^ 2) or 0
    most = math.max(most, now)
    foe.x, foe.z = who.x - 1.5, who.z
    who.charge = math.min(who.charge + 20, 900)
  end
  return most
end

test("footwork: nobody runs on and on from an enemy who follows", function()
  local bow, mage = chased(archer(1.5), 20), chased(person(2, "party", 1.5, 0, 1, { action = 0, far = 10 }), 20)
  assert(bow > 3 and bow < 5.2, "bow " .. bow); assert(mage > 2 and mage < 4.2, "mage " .. mage)
  local fighter = chased(person(2, "party", 1.5, 0, 1, { ranged = false, reach = 1, middle = 1.8, far = 2.2, full = 900 }), 20)
  assert(fighter < 6.5, "fighter " .. fighter)
end)

test("leader: walks away to shoot like anyone else while the player lets go", function()
  local bow = archer(1.5, { leader = true })
  local shots = duel(bow, 15)
  assert(#shots >= 4, "shots " .. #shots)
  for _, shot in ipairs(shots) do assert(shot.gap >= 2.5, "shot at " .. shot.gap) end
  assert(bow.x > 4.3 and bow.x < 6, "stands at " .. bow.x)
end)

test("leader: neither walks nor waits while the player moves them, nor right after, nor if turned off", function()
  local bow = archer(1.5, { leader = true, steered = true })
  local shots = duel(bow, 10)
  eq(bow.x, 1.5); assert(shots[1].time <= 2.6, "first at " .. shots[1].time)
  local plan, list = planner.new(), { person(1, "enemy", 0, 0, 2), bow }
  local function count(p) local _, held, walks = p:plan(list, 0.1); local n = #held; for _, w in ipairs(walks) do if w.id == 2 then n = n + 1 end end return n end
  bow.state, bow.steered = 4, nil
  eq(count(plan), 2); bow.steered = true; eq(count(plan), 0); bow.steered = nil; eq(count(plan), 0)
  for _ = 1, 8 do count(plan) end
  eq(count(plan), 2); eq(count(planner.new({ leader = false })), 0)
end)

test("leader: steps back to cast, but not to make room", function()
  local mage = person(2, "party", 1.5, 0, 1, { leader = true, action = 0, far = 10 })
  live({ person(1, "enemy", 0, 0, 2), mage }, 3); assert(mage.x > 3.9 and mage.x < 5, mage.x)
  local fighter = person(2, "party", 1.5, 0, 1, { leader = true })
  live({ person(1, "enemy", 0, 0, 2), fighter, person(3, "party", 1.5, 0.1, 1) }, 5); eq(fighter.x, 1.5); eq(fighter.z, 0)
end)

test("standoff: leaves melee, a distant bow and, if asked, enemies alone", function()
  local function count(bow, options)
    local moves, held, walks = planner.new(options):plan({ person(1, bow.side == "enemy" and "party" or "enemy", 0, 0, 2), bow }, 0.1)
    local mine = 0
    for _, walk in ipairs(walks) do if walk.id == 2 then mine = mine + 1 end end
    return #held, #moves, mine
  end
  local held, _, walks = count(archer(1.5)); eq(held, 1); eq(walks, 1)
  for _, bow in ipairs({ archer(1.5, { ranged = false, reach = 1 }), archer(9), archer(1.5, { state = 5 }) }) do
    local h, m, w = count(bow); eq(h, 0); eq(m, 0); eq(w, 0)
  end
  local foe = archer(1.5); foe.side = "enemy"
  eq(count(foe), 1)
  local h, _, w = count(foe, { enemies = false }); eq(h, 0); eq(w, 0)
end)

test("footwork: a caster steps back from an enemy, whoever the spell is for, and stays in range of them", function()
  for _, target in ipairs({ 1, 3 }) do
    local mage = person(2, "party", 1.5, 0, target, { action = 0, far = 10 })
    local list = { person(1, "enemy", 0, 0, 2), mage, person(3, "party", -3, 0, 1, { leader = true }) }
    live(list, 3)
    assert(apart(mage, list[1]) > (target == 1 and 3.9 or 3.5), target .. ": " .. apart(mage, list[1]))
    assert(apart(mage, find(list, target)) <= 8.6, target .. ": " .. apart(mage, find(list, target)))
  end
  local calm = person(2, "party", 6, 0, 1, { action = 0, far = 10 })
  live({ person(1, "enemy", 0, 0, 2), calm }, 3); eq(calm.x, 6)
end)

-- Everyone runs at 4 m/s from 8 m away and stops at arm's length. Returns the smallest gap between two centres after `seconds`.
local function runIn(side, count, seconds)
  local hero = person(1, side == "enemy" and "party" or "enemy", 0, 0, 2, { leader = true })
  local list, plan = { hero }, planner.new()
  for i = 1, count do list[i + 1] = person(1 + i, side, 8, 0.9 * (i - (count + 1) / 2), 1) end
  for _ = 1, seconds * 10 do
    local moves, _, walks = plan:plan(list, 0.1)
    apply(list, moves, walks)
    local walking = {}
    for _, walk in ipairs(walks) do walking[walk.id] = true end
    for i = 2, #list do
      local p, r = list[i], apart(list[i], hero)
      local step = walking[p.id] and 0 or math.min(0.4, math.max(0, r - 1.5))
      p.x, p.z = p.x * (1 - step / r), p.z * (1 - step / r)
    end
  end
  local least = math.huge
  for i = 2, #list do for k = i + 1, #list do least = math.min(least, apart(list[i], list[k])) end end
  return least
end

-- Fighters 2 and up against 1, whose target is `tank`. An attack takes `charge` seconds and only goes off within 2 m.
-- Returns per fighter how far out they got and how often they struck.
local function brawl(charge, seconds, tank, options, more)
  local list, plan, out, blows = { person(1, "enemy", 0, 0, tank, { action = 0, state = 9 }) }, planner.new(options), {}, {}
  for id = 2, 4 do
    list[id] = person(id, "party", 1.6 * math.cos(id * 2), 1.6 * math.sin(id * 2), 1, { ranged = false, reach = 1, middle = 1.8, far = 2 })
    for k, v in pairs(more or {}) do list[id][k] = v end
    out[id], blows[id] = 0, 0
  end
  for _ = 1, seconds * 10 do
    local moves, _, walks = plan:plan(list, 0.1)
    local led = {}
    for _, walk in ipairs(walks) do led[walk.id] = true end
    for _, walk in ipairs(walks) do
      local p, d = list[walk.id], nil
      d = apart(p, walk)
      if d > 0.3 then local step = math.min(0.2, d); p.x, p.z = p.x + (walk.x - p.x) * step / d, p.z + (walk.z - p.z) * step / d end
    end
    apply(list, moves, {})
    for id = 2, 4 do
      local p = list[id]
      local r = apart(p, list[1])
      out[id] = math.max(out[id], r)
      if p.state ~= 4 then
        p.rest = p.rest - 0.1
        if p.rest <= 0 then p.state, p.charge = 4, 0 end
      else
        p.charge = math.min(p.charge + p.full * 0.1 / charge, p.full)
        if not led[id] and r > 1.8 then p.x, p.z = p.x * (r - 0.2) / r, p.z * (r - 0.2) / r end
        if p.charge >= p.full and r <= 2 then blows[id] = blows[id] + 1; p.state, p.rest = 10, 1 end
      end
    end
  end
  return out, blows
end

test("melee: drops back between blows and loses none, while the one under attack stands firm", function()
  local out, blows = brawl(4, 60, 2)
  local _, usual = brawl(4, 60, 2, { melee = false })
  assert(out[2] < 2.1, "stood firm at " .. out[2])
  for id = 3, 4 do
    assert(out[id] > 3 and out[id] < 4.6, id .. " got to " .. out[id])
    assert(blows[id] >= usual[id], id .. ": " .. blows[id] .. " blows instead of " .. usual[id])
  end
end)

test("melee: stays with quick blows, if turned off, and with the leader moved by the player", function()
  for _, case in ipairs({ { 2, 2 }, { 4, 2, { melee = false } }, { 4, 9, nil, { leader = true, steered = true } }, { 4, 9, nil, { action = 169 } } }) do
    local out = brawl(case[1], 20, case[2], case[3], case[4])
    for id = 3, 4 do assert(out[id] < 2.1, "got to " .. out[id]) end
  end
  assert(brawl(4, 20, 9, nil, { leader = true })[3] > 2.8)
end)

test("melee: further back late in a fight than at the start", function()
  assert(brawl(6, 9, 2)[3] + 0.3 < brawl(6, 60, 2)[3])
end)

test("planner: those who run in are apart soon after they arrive", function()
  for _, side in ipairs({ "enemy", "party" }) do
    for count = 2, 4 do
      local least = runIn(side, count, 5)
      assert(least > 1.2, side .. " " .. count .. ": " .. least)
    end
  end
end)

test("planner: never moves a leader who fights up close, the large, the fixed, or anyone without a target", function()
  for _, more in ipairs({ { leader = true }, { radius = 3 }, { fixed = true }, { target = false }, { body = false } }) do
    local list = { person(1, "enemy", 0, 0, 2), person(2, "party", 2, 0, 1, more), person(3, "party", 2, 0.3, 1) }
    local plan = planner.new()
    for _ = 1, 5 do
      local moves, _, walks = plan:plan(list, 0.1)
      for _, move in ipairs(moves) do assert(move.body ~= 2) end
      for _, walk in ipairs(walks) do assert(walk.id ~= 2) end
    end
  end
end)

test("planner: enemies stay where they are if asked, and an empty list is fine", function()
  local list = { person(1, "party", 0, 0, 2), person(2, "enemy", 2, 0, 1), person(3, "enemy", 2, 0.3, 1) }
  eq(live(list, 2, { enemies = false }), 0)
  eq(#planner.new():plan(nil, 0.1), 0)
end)

test("planner: random crowds are never moved too fast or to nowhere", function()
  for seed = 1, 300 do
    math.randomseed(seed)
    local list = {}
    for i = 1, math.random(2, 14) do
      local side = i % 3 == 0 and "party" or "enemy"
      list[i] = person(i, side, math.random() * 6, math.random() * 6, math.random(1, 14),
        { radius = 0.2 + math.random(), ranged = i % 4 == 0, reach = i % 4 == 0 and 10 or 1, action = i % 5 == 0 and 20 or 150, state = math.random(3, 5) })
    end
    local plan = planner.new()
    for _ = 1, 30 do
      local moves, _, walks = plan:plan(list, 0.1)
      for _, walk in ipairs(walks) do assert(walk.x == walk.x and walk.z == walk.z and math.abs(walk.x) + math.abs(walk.z) < 60, "seed " .. seed) end
      for _, move in ipairs(moves) do
        local speed = math.sqrt(move.x ^ 2 + move.z ^ 2)
        assert(speed <= planner.WALKING + 1e-6, "seed " .. seed .. " speed " .. speed)
      end
      for _, p in ipairs(list) do p.x, p.z = p.x + (math.random() - 0.5) * 0.4, p.z + (math.random() - 0.5) * 0.4 end
    end
  end
end)

local function port()
  local m, b = scene(), at.bodies
  m:putU16(at.imageBase, 0x5A4D); m:putBytes(b.hook, b.original); m:putBytes(at.walking.hook, at.walking.original); m:putBytes(at.leading.hook, at.leading.original)
  return m, pushPort.new((m:api()), at)
end

test("port: refuses a call that another mod has changed", function()
  local m, p = port(); m:putU8(at.bodies.hook, 0xE9)
  eq(p:install(), false)
  for _, place in ipairs({ at.walking, at.leading }) do
    m, p = port(); m:putU8(place.hook, 0xE9)
    eq(p:install(), false)
  end
end)

test("port: writes down who walks where", function()
  local m, p = port(); assert(p:install())
  local api, s = m:api(), p.symbols
  p:walk({ { id = 0x123456789, x = 1, y = 2, z = 3 }, { id = 5, x = 0 / 0, y = 0, z = 0 } })
  eq(api.readU32(s.bs_walkers), 1); eq(api.readU64(s.bs_goals), 0x123456789)
  eq(api.readFloat(s.bs_goals + 8), 1); eq(api.readFloat(s.bs_goals + 12), 2); eq(api.readFloat(s.bs_goals + 16), 3)
  p:walk({}); eq(api.readU32(s.bs_walkers), 0)
end)

test("port: sends a list, never too far or too many, and an empty one to stop", function()
  local m, p = port(); assert(p:install())
  local api, s = m:api(), p.symbols
  p:send({ { body = 7, x = 0.5, z = -1 }, { body = 8, x = 100, z = 0 }, { body = 9, x = 0 / 0, z = 0 } }, 0.02)
  eq(api.readU32(s.bs_count), 2); eq(api.readU32(s.bs_orders), 7)
  assert(math.abs(api.readFloat(s.bs_orders + 4) - 0.01) < 1e-6); assert(math.abs(api.readFloat(s.bs_orders + 8) + 0.02) < 1e-6)
  assert(math.abs(api.readFloat(s.bs_orders + 16) - pushPort.LONGEST) < 1e-6)
  local many = {}
  for i = 1, 50 do many[i] = { body = i, x = 0, z = 0 } end
  p:send(many, 0.02); eq(api.readU32(s.bs_count), pushPort.MOST)
  p:send({}, 0); eq(api.readU32(s.bs_count), 0)
end)

test("port: holds only an attack that charges past the mark", function()
  local m, p = port(); assert(p:install())
  local a, api = at.actors, m:api()
  local function after(state, action, charge, full)
    m:putU8(POOL + a.state, state); m:putU16(POOL + a.action, action); m:putS32(POOL + a.charge, charge); m:putS32(POOL + a.full, full)
    p:hold({ { id = POOL, charge = 850 } })
    return api.readS32(POOL + a.charge)
  end
  eq(after(4, 150, 900, 1000), 850); eq(after(4, 150, 500, 1000), 500)
  eq(after(5, 150, 900, 1000), 900); eq(after(4, 0, 900, 1000), 900); eq(after(4, 150, 900, 800), 900)
end)

print(passed .. " passed, " .. failed .. " failed")
if failed > 0 then os.exit(1) end
