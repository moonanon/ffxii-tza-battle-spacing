-- Tells people where to walk, holds attacks back, and adds small pushes to the ones the game works out for bodies that
-- overlap. The game then moves everyone itself, walls included. A push is carried out once, on the game's thread.
local M = {}
M.__index = M

M.MOST = 32          -- orders at a time
M.LONGEST = 0.09     -- metres in one go, whatever is asked

-- bs_walk replaces the goal (rdx) and the place it is measured from (r8) for the actors in bs_goals: actor, x, y, z.
-- While an action charges the way of walking (+0x40) is 1, in which nobody within range of their target takes a step.
-- 0 walks to the goal whatever the range. Once charged, everything is left to the game.
-- bs_lead answers "are their gambits on" with yes for those same actors while their action charges.
-- An order is the number of a body, x and z. 0x2B4E4C0 is the first body: +0x100 and +0x108 its push, +0xEC set if it has one.
M.stub = [[
bs_hook:
  sub rsp,0x28
  call 0x003DAC70
  mov r8d,[bs_count]
  mov dword ptr [bs_count],0x00
  cmp r8d,0x20
  ja bs_return
  lea r9,[bs_orders]
bs_next:
  test r8d,r8d
  je bs_return
  mov eax,[r9]
  cmp eax,0x80
  jae bs_skip
  imul rax,rax,0x130
  add rax,0x02B4E4C0
  movss xmm0,[r9+0x04]
  addss xmm0,[rax+0x100]
  movss [rax+0x100],xmm0
  movss xmm0,[r9+0x08]
  addss xmm0,[rax+0x108]
  movss [rax+0x108],xmm0
  mov byte ptr [rax+0xEC],0x01
bs_skip:
  add r9,0x0C
  dec r8d
  jmp bs_next
bs_return:
  add rsp,0x28
  ret

bs_walk:
  mov dword ptr [rcx+0x40],0x01
  mov eax,[rdi+0x768]
  cmp eax,[rdi+0x76C]
  jge bs_go
  mov r9d,[bs_walkers]
  cmp r9d,0x20
  ja bs_go
  lea r10,[bs_goals]
bs_look:
  test r9d,r9d
  je bs_go
  cmp [r10],rdi
  je bs_found
  add r10,0x18
  dec r9d
  jmp bs_look
bs_found:
  mov rax,[r10+0x08]
  mov [rdx],rax
  mov [r8],rax
  mov eax,[r10+0x10]
  mov [rdx+0x08],eax
  mov [r8+0x08],eax
  mov dword ptr [rcx+0xD0],0x3E99999A
  mov dword ptr [rcx+0x40],0x00
bs_go:
  jmp 0x00319110

bs_lead:
  cmp byte ptr [rdi+0x6B4],0x04
  jne bs_ask
  mov r9d,[bs_walkers]
  cmp r9d,0x20
  ja bs_ask
  lea r10,[bs_goals]
bs_seek:
  test r9d,r9d
  je bs_ask
  cmp [r10],rdi
  je bs_yes
  add r10,0x18
  dec r9d
  jmp bs_seek
bs_yes:
  mov eax,0x01
  ret
bs_ask:
  jmp 0x0030BCD0

  .align 0x10
bs_count:
  .dd 0x00
bs_orders:
]] .. string.rep("  .dd 0x00\n", 3 * M.MOST) .. [[
  .align 0x10
bs_walkers:
  .dd 0x00
  .align 0x10
bs_goals:
]] .. string.rep("  .dd 0x00\n", 6 * M.MOST)

M.symbols = { "bs_hook", "bs_count", "bs_orders", "bs_walk", "bs_walkers", "bs_goals", "bs_lead" }

function M.new(memory, addresses) return setmetatable({ memory = memory, at = addresses }, M) end

function M:install()
  local m, at = self.memory, self.at
  if m.readU16(at.imageBase) ~= 0x5A4D then return false, "unsupported game version" end
  for _, place in ipairs({ at.bodies, at.walking, at.leading }) do
    for i, byte in ipairs(place.original) do
      if m.readU8(place.hook + i - 1) ~= byte then return false, "hook already used by another mod" end
    end
  end
  if m.assemble(M.stub, M.symbols) == 0 then return false, "could not assemble the hook" end
  local symbols = {}
  for _, name in ipairs(M.symbols) do
    symbols[name] = m.getSymbol(name)
    if symbols[name] == 0 then return false, "missing symbol " .. name end
  end
  if m.assemble("call %bs_hook%", at.bodies.hook) == 0 or m.assemble("call %bs_walk%", at.walking.hook) == 0
     or m.assemble("call %bs_lead%", at.leading.hook) == 0 then
    return false, "could not patch the hook"
  end
  self.symbols = symbols
  return true
end

-- moves: { { body, x, z } } in metres per second, dt: seconds they are for.
function M:send(moves, dt)
  local m, s, count = self.memory, self.symbols, 0
  m.writeU32(s.bs_count, 0)  -- first, so the game never sees half a list
  for _, move in ipairs(moves) do
    local x, z = move.x * dt, move.z * dt
    local long = math.sqrt(x * x + z * z)
    if long > M.LONGEST then x, z = x * M.LONGEST / long, z * M.LONGEST / long end
    if count < M.MOST and x == x and z == z then
      local order = s.bs_orders + 12 * count
      m.writeU32(order, move.body); m.writeFloat(order + 4, x); m.writeFloat(order + 8, z)
      count = count + 1
    end
  end
  if count > 0 then m.writeU32(s.bs_count, count) end
end

-- walks: { { id, x, y, z } }. They hold until the next call. A list read while it is written costs one frame of
-- someone else's goal at worst, so the old one stays in force instead of a gap.
function M:walk(walks)
  local m, s, count = self.memory, self.symbols, 0
  for _, walk in ipairs(walks) do
    if count < M.MOST and walk.x == walk.x and walk.z == walk.z then
      local goal = s.bs_goals + 24 * count
      m.writeU32(goal, walk.id & 0xFFFFFFFF); m.writeU32(goal + 4, walk.id >> 32)
      m.writeFloat(goal + 8, walk.x); m.writeFloat(goal + 12, walk.y); m.writeFloat(goal + 16, walk.z)
      count = count + 1
    end
  end
  m.writeU32(s.bs_walkers, count)
end

-- holds: { { id, charge } }. The game lets an attack go once it is charged, so keeping the charge down keeps it waiting.
function M:hold(holds)
  local m, a = self.memory, self.at.actors
  for _, hold in ipairs(holds) do
    if m.readU8(hold.id + a.state) == a.charging and m.readU16(hold.id + a.action) == a.attack
       and hold.charge < m.readS32(hold.id + a.full) and m.readS32(hold.id + a.charge) > hold.charge then
      m.writeU32(hold.id + a.charge, hold.charge)
    end
  end
end

return M
