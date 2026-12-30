-- Turns samples into lines of a table, for fights only: those where a party member and an enemy have each other as target.
local M = {}
M.__index = M

local AFTER_SECONDS = 3   -- keep writing this long after a fight
local RANGE = 30          -- metres from the leader

M.HEADER = "time,id,side,leader,x,y,z,facing,target,distance,action,done,close,middle,far,ranged,reach,push,state,charge,full,held,walk,steered"

function M.new() return setmetatable({ time = 0, left = 0 }, M) end

local function apart(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end

-- Returns the lines for this sample, none outside a fight. moves, holds, walks: what the planner answered to it.
function M:lines(list, dt, moves, holds, walks)
  self.time, self.left = self.time + dt, self.left - dt
  local byId, leader = {}, nil
  for _, a in ipairs(list or {}) do byId[a.id] = a; if a.leader then leader = a end end
  if not leader then return {} end
  for _, a in ipairs(list) do
    local target = a.target and byId[a.target]
    if target and target.side ~= a.side and apart(a, leader) <= RANGE then self.left = AFTER_SECONDS end
  end
  if self.left <= 0 then return {} end
  local push = {}
  for _, move in ipairs(moves or {}) do push[move.body] = math.sqrt(move.x ^ 2 + move.z ^ 2) end
  local held = {}
  for _, hold in ipairs(holds or {}) do held[hold.id] = true end
  local why = {}
  for _, walk in ipairs(walks or {}) do why[walk.id] = walk.why end
  local lines = {}
  for _, a in ipairs(list) do
    if apart(a, leader) <= RANGE then
      local target = a.target and byId[a.target]
      lines[#lines + 1] = string.format("%.2f,%X,%s,%d,%.2f,%.2f,%.2f,%.2f,%s,%s,%d,%d,%.2f,%.2f,%.2f,%s,%s,%.2f,%d,%d,%d,%d,%s,%d",
        self.time, a.id, a.side, a.leader and 1 or 0, a.x, a.y, a.z, a.facing, target and string.format("%X", target.id) or "",
        target and string.format("%.2f", apart(a, target)) or "", a.action, a.done and 1 or 0, a.close, a.middle, a.far,
        a.ranged == nil and "" or a.ranged and "1" or "0", a.reach and string.format("%.1f", a.reach) or "",
        a.body and push[a.body] or 0,
        a.state, a.charge, a.full, held[a.id] and 1 or 0, why[a.id] or "", a.steered and 1 or 0)
    end
  end
  return lines
end

return M
