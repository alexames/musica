-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Values that change over time, such as the tempo of a song.
-- @module musica.timeline

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local exact_beats = beat.exact_beats
local isinstance = llx.isinstance

--- A value that changes at given times.
-- @type Timeline
-- @usage
-- song.tempo = Timeline{{0, Tempo(120)}, {16, Tempo(90)}}
-- song.tempo:at(20) --> Tempo(90)
Timeline = class 'Timeline' {
  --- Constructor.
  -- @function Timeline:__init
  -- @tparam Timeline self
  -- @tparam[opt] table changes Pairs of a time in beats and the value from
  -- then on, in any order
  __init = function(self, changes)
    self._changes = llx.List{}
    for _, change in ipairs(changes or {}) do
      self:set(change[1], change[2])
    end
  end,

  --- Sets the value from a time until the next change.
  -- @function Timeline:set
  -- @tparam Timeline self
  -- @tparam number time Time in beats, from 0
  -- @param value The value
  set = function(self, time, value)
    if type(time) ~= 'number' or time < 0 then
      error('Timeline: a time must be a number from 0', 2)
    end
    if value == nil then
      error('Timeline: a change needs a value', 2)
    end
    time = exact_beats(time)
    local changes = self._changes
    local i = #changes
    while i > 0 and changes[i].time > time do i = i - 1 end
    if i > 0 and changes[i].time == time then
      changes[i].value = value
    else
      table.insert(changes, i + 1, {time = time, value = value})
    end
  end,

  --- Returns the value at a time, or nil before the first change.
  -- @function Timeline:at
  -- @tparam Timeline self
  -- @tparam number time Time in beats
  at = function(self, time)
    time = exact_beats(time)
    local value
    for _, change in ipairs(self._changes) do
      if change.time > time then break end
      value = change.value
    end
    return value
  end,

  --- Iterates over the changes in order: `for time, value in t:changes()`.
  -- @function Timeline:changes
  -- @tparam Timeline self
  changes = function(self)
    local i = 0
    return function()
      i = i + 1
      local change = self._changes[i]
      if change then return change.time, change.value end
    end
  end,

  --- Number of changes, the first value included.
  __len = function(self)
    return #self._changes
  end,

  __eq = function(self, other)
    local a, b = self._changes, other._changes
    if #a ~= #b then return false end
    for i = 1, #a do
      if a[i].time ~= b[i].time or a[i].value ~= b[i].value then
        return false
      end
    end
    return true
  end,

  __tostring = function(self)
    local parts = {}
    for time, value in self:changes() do
      table.insert(parts, compat.format('{%s, %s}', time, value))
    end
    return 'Timeline{' .. table.concat(parts, ', ') .. '}'
  end,
}

--- Returns a Timeline for something that may not be one.
-- @param value A Timeline, nil, or a value that never changes
-- @treturn Timeline The same Timeline, an empty one, or one with the value
-- from time 0
function timeline_of(value)
  if value == nil then return Timeline{} end
  if isinstance(value, Timeline) then return value end
  return Timeline{{0, value}}
end

return _M
