-- Someone with a ranged weapon wants to be further from a target that is too close, and does not shoot until there is room.
-- All distances are shares of the weapon's range, measured between the two bodies.
local M = {}
M.__index = M

M.TOO_CLOSE = 0.25    -- nearer than this no shot goes off (2.5 m with a bow)
M.BACK_FROM = 0.3     -- nearer than this they walk away
M.BACK_TO = 0.45      -- to here
M.PATIENCE = 2.5      -- seconds a shot is held back at most, for those who are followed
M.HOLD_AT = 0.85      -- share of the charge at which it is held
M.LEAST_RANGE = 5     -- metres; weapons with less are left alone

local ATTACK, CHARGING = 150, 4

function M.new() return setmetatable({ known = {} }, M) end

-- One of them, or everyone.
function M:forget(id) if id then self.known[id] = nil else self.known = {} end end

-- a and target as the observer read them, gap: metres between their bodies.
-- Returns how far to get, in metres between the bodies, or nil, and the charge to stay at or nil.
function M:check(a, target, gap, dt)
  if a.ranged ~= true or (a.reach or 0) < M.LEAST_RANGE or a.action ~= ATTACK then self.known[a.id] = nil; return nil, nil end
  local own = self.known[a.id] or { held = 0, backs = false }
  self.known[a.id] = own
  local share = gap / a.reach
  own.backs = share < (own.backs and M.BACK_TO - 0.05 or M.BACK_FROM)
  local far = own.backs and M.BACK_TO * a.reach or nil
  if a.state ~= CHARGING or (a.full or 0) <= 0 or share >= M.TOO_CLOSE then own.held = 0; return far, nil end
  local most = math.floor(a.full * M.HOLD_AT)
  if a.charge >= most then own.held = own.held + dt end
  return far, own.held <= M.PATIENCE and most or nil
end

return M
