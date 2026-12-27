-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Non-music utilities.
-- Provides general utility functions and classes used throughout musica.
-- @module musica.util

local llx = require 'llx'
local compat = require 'llx.compat'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local isinstance = llx.isinstance
local List = llx.List
local tointeger = llx.tointeger

--- A unique symbol for testing equality.
-- For when you want a symbol that is unique, but whose value has no meaning.
-- @type UniqueSymbol
UniqueSymbol = class 'UniqueSymbol' {
  __init = function(self, repr_str)
    self.repr_str = repr_str
  end,

  __repr = function(self)
    return self.repr_str
  end,
}

--- Creates a multi-index function for class indexing.
-- @param callback The callback to invoke for numeric indices
-- @return The multi-index function
function multi_index(callback)
  return function(self, index)
    if isinstance(index, llx.Number) then
      return callback(self, index)
    elseif isinstance(index, llx.Table) then
      local results = List{}
      for i, v in ipairs(index) do
        results[i] = self[v]
      end
      return results
    else
      local __defaultindex = llx.getmetafield(self, '__defaultindex')
      return __defaultindex(self, index)
    end
  end
end

--- Converts a list of intervals to cumulative indices.
-- @param intervals List of interval values
-- @return List of cumulative indices
function intervals_to_indices(intervals)
  local index = 0
  local indices = List{}
  for i, interval in ipairs(intervals) do
    indices:insert(index)
    index = index + tointeger(interval)
  end
  indices:insert(index)
  return indices
end

--- Returns a function that gives a whole number from low to high.
-- Unlike math.random, it gives the same numbers on every Lua.
-- @tparam number seed
-- @treturn function Takes two whole numbers, the lower first
function random_source(seed)
  if seed ~= seed or seed == math.huge or seed == -math.huge then
    error('A seed must be a finite number', 2)
  end
  local state = math.floor(seed) % 2147483646 + 1
  local function advance()
    -- Exact in a double, which is all that Lua 5.1 has.
    state = state * 48271 % 2147483647
    return state
  end
  -- Seeds close together start with numbers close together.
  for _ = 1, 8 do advance() end
  return function(low, high)
    return low + advance() % (high - low + 1)
  end
end

--- Gets an extended index that wraps around with interval offset.
-- @param index The index to look up
-- @param indices The list of base indices
-- @param interval The interval to add for each wrap
-- @return The extended index value
function extended_index(index, indices, interval)
  local extension_index = compat.floordiv(index, #indices)
  local extension_offset = interval * extension_index
  return indices[index % #indices + 1] + extension_offset
end

return _M
