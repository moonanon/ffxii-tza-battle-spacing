-- Reads everyone who takes part in a battle. Never writes to the game.
--   sample() = { { id, side = "party" or "enemy", leader = true or nil, steered = true while the player moves them, x, y, z, facing, target = id or nil, action, done,
--                  close, middle, far = metres, ranged = true, false or nil, reach = metres or nil,
--                  body = its number or nil, radius = metres, fixed = true if the game never lets it be pushed,
--                  state = how far the action is, charge, full } }, or nil
local M = {}
M.__index = M

function M.new(memory, addresses) return setmetatable({ memory = memory, at = addresses }, M) end

function M:isKnownGame()
  local s = self.at.signature
  for i, byte in ipairs(s.bytes) do if self.memory.readU8(s.address + i - 1) ~= byte then return false end end
  return true
end

function M:isPaused()
  local s = self.at.state
  return self.memory.readU64(s.autoPause) ~= 0 or self.memory.readU64(s.manualPause) ~= 0
end

function M:partyRecords()
  local m, s = self.memory, self.at.save
  if m.readU64(s.pointer) ~= s.party or m.readU32(s.party) ~= s.marker then return nil end
  local records, leader = {}, m.readU8(s.party + s.leader)
  for slot = 0, s.slotCount - 1 do
    local id = m.readU16(s.party + s.slots + 2 * slot) & 0xFF
    if id <= s.maxMember then records[s.party + s.records + id * s.recordSize] = id == leader and "leader" or "member" end
  end
  return records
end

function M:resolve(handle)
  local m, h, u = self.memory, self.at.handles, self.at.unit
  if handle == 0 or (m.readU8(h.gate) & 0x10) == 0 then return nil end
  local class, index = (handle >> 16) & 0xF, handle & 0xFFFF
  if class >= 5 then return nil end
  local manager = h.manager + class * h.stride
  local list = m.readU64(manager + 8)
  if list == 0 or m.readU64(manager) == 0 or (m.readU8(manager + 0x10) & 1) == 0 then return nil end
  if index >= m.readS32(manager + 0x20) or index >= m.readS32(list) then return nil end
  local unit = m.readU64(list + 8 + 8 * index)
  if unit == 0 or m.readU16(unit + u.generation) ~= (handle >> 20) & 0x7FF then return nil end
  local actor = m.readU64(unit + u.actor)
  return actor ~= 0 and actor or nil
end

function M:weaponOf(record)
  local m, l = self.memory, self.at.weapons
  local list, index = m.readU64(l.descriptor), m.readU16(record + self.at.actors.recordWeapon) - l.first
  if list == 0 or m.readU16(list + l.stride) ~= l.rowSize or index < 0 or index >= m.readU16(list + l.count) then return nil end
  local rows = m.readU32(list + l.rows)
  if rows < 0x10000 then return nil end
  local row = rows + index * l.rowSize
  local reach = m.readU8(row + l.reach)
  if m.readU8(row + l.category) > l.lastCategory or reach == 0 then return nil end
  return m.readU8(row + l.distance) == l.ranged, reach / 10
end

-- The number of the unit's body, its radius, and whether it can never be pushed. Nil if it has none that counts.
function M:bodyOf(unit)
  local m, u, b = self.memory, self.at.unit, self.at.bodies
  local model = m.readU64(unit + u.model)
  local body = model ~= 0 and m.readU64(model + u.modelBody) or 0
  local index, rest = (body - b.pool) // b.stride, (body - b.pool) % b.stride
  if body == 0 or rest ~= 0 or index < 0 or index >= b.count or m.readU8(body + b.solid) == 0 then return nil end
  local radius = math.max(m.readFloat(body + b.width), m.readFloat(body + b.depth))
  if not (radius > 0 and radius < 100) then return nil end
  return index, radius, m.readFloat(body + b.weight) < 0
end

function M:read(actor, record, member)
  local m, a, u = self.memory, self.at.actors, self.at.unit
  local unit = m.readU64(actor + a.unit)
  local kind = unit ~= 0 and m.readU8(unit + u.kind) >> 5
  if kind ~= 1 and kind ~= 3 then return nil end
  local place = m.readU64(unit + u.position)
  if place == 0 then return nil end
  local ranged, reach = self:weaponOf(record)
  local body, radius, fixed
  if kind == 3 then body, radius, fixed = self:bodyOf(unit) end
  return { id = actor, side = member and "party" or "enemy", leader = member == "leader" or nil,
           steered = m.readU32(actor + a.flags) & a.steered ~= 0,
           x = m.readFloat(place), y = m.readFloat(place + 4), z = m.readFloat(place + 8), facing = m.readFloat(place + u.facing[kind]),
           target = self:resolve(m.readU32(actor + a.targetHandle)), action = m.readU16(actor + a.action),
           done = (m.readU32(actor + a.progress) & 0x02) ~= 0,
           close = m.readFloat(actor + a.close), middle = m.readFloat(actor + a.middle), far = m.readFloat(actor + a.far),
           ranged = ranged, reach = reach, body = body, radius = radius, fixed = fixed,
           state = m.readU8(actor + a.state), charge = m.readS32(actor + a.charge), full = m.readS32(actor + a.full) }
end

function M:sample()
  local m, a, s = self.memory, self.at.actors, self.at.state
  if m.readU8(s.gameState) ~= 2 or m.readU32(s.mapLoadState) ~= 1 then return nil end
  local records, base, count = self:partyRecords(), m.readU64(a.poolPointer), m.readS32(a.count)
  if not records or base == 0 or count <= 0 or count > a.maxCount then return nil end
  local list = {}
  for i = 0, count - 1 do
    local actor = base + i * a.stride
    local record = m.readU64(actor + a.record)
    if record ~= 0 and (m.readU8(actor + a.flags) & 0x10) ~= 0 and (records[record] or m.readU8(record + a.recordSide) == 1)
       and m.readS32(record + a.recordHp) > 0 then
      list[#list + 1] = self:read(actor, record, records[record])
    end
  end
  return list
end

return M
