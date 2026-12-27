-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Rhythm representation and operations.
-- Provides utilities for working with rhythmic patterns and note durations.
-- @module musica.rhythm

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local exact_beats = beat.exact_beats
local List = llx.List

--- Rhythm class representing a sequence of note durations.
-- A negative duration is a rest: Rhythm{1, -0.5, 0.5}. One of 0 takes no time,
-- and nothing is played for it.
-- @type Rhythm
Rhythm = class 'Rhythm' {
  --- Constructor.
  -- @function Rhythm:__init
  -- @tparam Rhythm self
  -- @tparam table args Table with 'durations' (list of numbers)
  __init = function(self, args)
    if type(args) == 'table' and args.durations then
      self.durations = List(args.durations)
    elseif type(args) == 'table' and #args > 0 then
      -- Allow Rhythm{1, 0.5, 0.5} shorthand
      self.durations = List(args)
    else
      self.durations = List{}
    end
  end,

  --- Get total duration of the rhythm
  -- @return Sum of all durations
  total_duration = function(self)
    local total = 0
    for _, duration in ipairs(self.durations) do
      total = exact_beats(total + math.abs(duration))
    end
    return total
  end,

  --- Augment rhythm (multiply all durations by factor).
  -- @function Rhythm:augment
  -- @tparam Rhythm self
  -- @tparam number factor Multiplication factor
  -- @treturn Rhythm New Rhythm with augmented durations
  augment = function(self, factor)
    local new_durations = List{}
    for _, duration in ipairs(self.durations) do
      new_durations:insert(exact_beats(duration * factor))
    end
    return Rhythm{durations = new_durations}
  end,

  --- Diminish rhythm (divide all durations by factor).
  -- @function Rhythm:diminish
  -- @tparam Rhythm self
  -- @tparam number factor Division factor
  -- @treturn Rhythm New Rhythm with diminished durations
  diminish = function(self, factor)
    return self:augment(1.0 / factor)
  end,

  --- Repeat rhythm n times.
  -- @function Rhythm:repeat_pattern
  -- @tparam Rhythm self
  -- @tparam number n Number of repetitions
  -- @treturn Rhythm New Rhythm with repeated pattern
  repeat_pattern = function(self, n)
    local new_durations = List{}
    for i = 1, n do
      for _, duration in ipairs(self.durations) do
        new_durations:insert(duration)
      end
    end
    return Rhythm{durations = new_durations}
  end,

  --- Reverse rhythm
  -- @return New Rhythm with reversed durations
  retrograde = function(self)
    local new_durations = List{}
    for i = #self.durations, 1, -1 do
      new_durations:insert(self.durations[i])
    end
    return Rhythm{durations = new_durations}
  end,

  --- Starts the rhythm later in its own cycle.
  -- @function Rhythm:rotate
  -- @tparam Rhythm self
  -- @tparam number n How many durations to move from the start to the end
  -- @treturn Rhythm
  rotate = function(self, n)
    if n % 1 ~= 0 then
      error('Rhythm:rotate: a whole number is needed', 2)
    end
    local new_durations = List{}
    local count = #self.durations
    for i = 1, count do
      new_durations[i] = self.durations[(i - 1 + n) % count + 1]
    end
    return Rhythm{durations = new_durations}
  end,

  --- Number of durations, rests included.
  __len = function(self)
    return #self.durations
  end,

  --- Check equality of two rhythms.
  -- Rhythms are equal if they have the same sequence of durations.
  __eq = function(self, other)
    return self.durations == other.durations
  end,

  __tostring = function(self)
    local duration_strs = {}
    for i, duration in ipairs(self.durations) do
      table.insert(duration_strs, tostring(duration))
    end
    return compat.format('Rhythm{%s}', table.concat(duration_strs, ', '))
  end,
}

-- Common note durations (in quarter note units)
whole_note = 4.0
half_note = 2.0
quarter_note = 1.0
eighth_note = 0.5
sixteenth_note = 0.25
thirty_second_note = 0.125

-- Dotted note durations
dotted_whole = whole_note * 1.5      -- 6.0
dotted_half = half_note * 1.5        -- 3.0
dotted_quarter = quarter_note * 1.5  -- 1.5
dotted_eighth = eighth_note * 1.5    -- 0.75

-- Triplet note durations (divide by 3 instead of 2)
quarter_triplet = quarter_note * 2 / 3  -- 0.667
eighth_triplet = eighth_note * 2 / 3    -- 0.333
sixteenth_triplet = sixteenth_note * 2 / 3  -- 0.167

--- Generate a steady pulse of equal subdivisions.
-- @tparam number subdivision Duration of each pulse (in beats)
-- @tparam number beats Total duration to fill
-- @treturn Rhythm A rhythm of equal subdivisions filling the given duration
function pulse(subdivision, beats)
  local count = math.floor(beats / subdivision + 0.5)
  local durations = List{}
  for i = 1, count do
    durations:insert(subdivision)
  end
  return Rhythm{durations=durations}
end

--- Fit a number of equal notes into a time: tuplet(3, 2) is a triplet of
-- quarter notes.
-- @tparam number count A whole number, at least 1
-- @tparam number beats Above 0
-- @treturn Rhythm
function tuplet(count, beats)
  if count < 1 or count % 1 ~= 0 or not (beats > 0) then
    error('tuplet: a whole number of notes and a time above 0 are needed', 2)
  end
  local durations = List{}
  for i = 1, count do durations[i] = exact_beats(beats / count) end
  return Rhythm{durations=durations}
end

--- Spread some notes over steps as evenly as whole steps allow.
-- Many traditional rhythms are of this kind: 3 in 8 is the tresillo, and 5 in 8
-- rotated by 2 steps the cinquillo. Each note lasts until the next.
-- @tparam number hits Number of notes
-- @tparam number steps Number of steps
-- @tparam[opt=0.25] number step_duration Length of a step in beats
-- @tparam[opt=0] number rotation Steps to begin later in the cycle, which may
-- make the rhythm begin with a rest
-- @treturn Rhythm
function euclidean_rhythm(hits, steps, step_duration, rotation)
  step_duration = step_duration or 0.25
  rotation = rotation or 0
  if hits < 0 or steps < 1 or hits > steps
      or hits % 1 ~= 0 or steps % 1 ~= 0 or rotation % 1 ~= 0 then
    error('euclidean_rhythm: hits and steps must be whole numbers, with at'
      .. ' most as many hits as steps', 2)
  end
  if not (step_duration > 0) then
    error('euclidean_rhythm: a step must last more than 0 beats', 2)
  end
  local durations = List{}
  local length, is_rest = 0, true
  local function finish()
    if length > 0 then
      durations:insert(
        exact_beats(length * step_duration) * (is_rest and -1 or 1))
    end
    length = 0
  end
  for step = 0, steps - 1 do
    if ((step + rotation) % steps) * hits % steps < hits then
      finish()
      is_rest = false
    end
    length = length + 1
  end
  finish()
  return Rhythm{durations=durations}
end

-- Common rhythmic patterns
common_patterns = {
  -- Simple patterns
  whole = Rhythm{whole_note},
  half_half = Rhythm{half_note, half_note},
  four_quarters = Rhythm{
    quarter_note, quarter_note,
    quarter_note, quarter_note,
  },
  eight_eighths = Rhythm{eighth_note, eighth_note, eighth_note, eighth_note,
                        eighth_note, eighth_note, eighth_note, eighth_note},

  -- Dotted patterns
  dotted_quarter_eighth = Rhythm{dotted_quarter, eighth_note},

  -- Syncopated patterns
  eighth_quarter_eighth = Rhythm{eighth_note, quarter_note, eighth_note},

  -- Triplet patterns
  quarter_triplets = Rhythm{quarter_triplet, quarter_triplet, quarter_triplet},
}

return _M
