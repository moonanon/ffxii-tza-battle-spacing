-- Sparse little-endian memory with the subset of the loader's `memory` API the mod uses.
local M = {}
M.__index = M

function M.new() return setmetatable({ bytes = {} }, M) end

local function def(name, format)
  local size = string.packsize(format)
  M["put" .. name] = function(self, a, v)
    local s = string.pack(format, v)
    for i = 1, size do self.bytes[a + i - 1] = s:byte(i) end
  end
  M["get" .. name] = function(self, a)
    local t = {}
    for i = 1, size do t[i] = string.char(self.bytes[a + i - 1] or 0) end
    return (string.unpack(format, table.concat(t)))
  end
end
for name, format in pairs({ U8 = "<I1", U16 = "<I2", U32 = "<I4", S32 = "<i4", U64 = "<i8", Float = "<f" }) do
  def(name, format)
end

function M:putBytes(a, list) for i, b in ipairs(list) do self.bytes[a + i - 1] = b end end

-- The table handed to the mod: plain functions, like the loader's.
function M:api()
  local api, symbols, next = {}, {}, 0x10000000
  for _, name in ipairs({ "U8", "U16", "U32", "S32", "U64", "Float" }) do
    api["read" .. name] = function(a) return self["get" .. name](self, a) end
    api["write" .. name] = function(a, v) self["put" .. name](self, a, v) end
  end
  api.readArray = function(a, n)
    local t = {}
    for i = 1, n do t[i] = self.bytes[a + i - 1] or 0 end
    return t
  end
  api.assemble = function(_, names)
    if type(names) == "table" then
      for _, n in ipairs(names) do next = next + 0x100; symbols[n] = next end
      return next, 1
    end
    self:putBytes(names, { 0xE9, 1, 2, 3, 4, 0x90, 0x90 })
    return names, 7
  end
  api.getSymbol = function(n) return symbols[n] or 0 end
  return api, symbols
end

return M
