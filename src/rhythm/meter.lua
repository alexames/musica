-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'

local time_signature_module = require 'musica.time_signature'

local _ENV, _M = llx.environment.create_module_environment()

local exact_beats = beat.exact_beats

local class = llx.class
local isinstance = llx.isinstance
local List = llx.List
local TimeSignature = time_signature_module.TimeSignature

-- The number of beats (quarter notes) in the smallest note value a time
-- signature is derived with: a 128th note.
local SMALLEST_UNIT = 1 / 32

local function is_multiple(value, unit)
  local ratio = value / unit
  return ratio == math.floor(ratio)
end

Pulse = class 'Pulse' {
  __init = function(self, duration)
    self.duration = duration or 1
  end,

  __eq = function(self, other)
    return isinstance(other, Pulse)
           and not isinstance(other, StressedPulse)
           and not isinstance(other, UnstressedPulse)
           and self.duration == other.duration
  end,

  __tostring = function(self)
    return compat.format('Pulse(%s)', self.duration)
  end,
}

StressedPulse = class 'StressedPulse' :extends(Pulse) {
  isStressed = function(self)
    return true
  end,

  __eq = function(self, other)
    return isinstance(other, StressedPulse)
           and self.duration == other.duration
  end,

  __tostring = function(self)
    return compat.format('StressedPulse(%s)', self.duration)
  end,
}

UnstressedPulse = class 'UnstressedPulse' :extends(Pulse) {
  isStressed = function(self)
    return false
  end,

  __eq = function(self, other)
    return isinstance(other, UnstressedPulse)
           and self.duration == other.duration
  end,

  __tostring = function(self)
    return compat.format('UnstressedPulse(%s)', self.duration)
  end,
}

-- The sequence of stressed and unstressed beats in a phrase.
Meter = class 'Meter' {
  __init = function(self, pulses)
    self.pulseSequence = pulses
  end,

  --- Returns the total duration of one measure in beats.
  duration = function(self)
    local total = 0
    for _, pulse in ipairs(self.pulseSequence) do
      total = exact_beats(total + pulse.duration)
    end
    return total
  end,

  --- Returns the duration of a given number of beats.
  beats = function(self, numberOfBeats)
    return numberOfBeats
  end,

  --- Returns the duration of a given number of measures.
  measures = function(self, numberOfMeasures)
    return exact_beats(numberOfMeasures * self:duration())
  end,

  --- Returns the TimeSignature that writes one measure of this meter.
  -- The denominator is the longest note value that divides every pulse, so
  -- pulses of 1, 1 and 1.5 beats give 7/8. Stresses are not represented.
  -- Raises when no note value down to a 128th divides the pulses.
  -- @treturn TimeSignature
  time_signature = function(self)
    local unit = 4
    while unit >= SMALLEST_UNIT do
      local divides = true
      for _, pulse in ipairs(self.pulseSequence) do
        divides = divides and is_multiple(pulse.duration, unit)
      end
      local numerator = self:duration() / unit
      if divides and numerator > 0 then
        return TimeSignature{numerator = math.floor(numerator),
                             denominator = math.floor(4 / unit)}
      end
      unit = unit / 2
    end
    error('Meter:time_signature: no time signature has these pulses', 2)
  end,

  __eq = function(self, other)
    return self.pulseSequence == other.pulseSequence
  end,

  __len = function(self)
    return #self.pulseSequence
  end,

  __tostring = function(self)
    local strs = {}
    for i, pulse in ipairs(self.pulseSequence) do
      strs[i] = tostring(pulse)
    end
    return 'Meter{' .. table.concat(strs, ', ') .. '}'
  end,
}

MeterProgression = class 'MeterProgression' {
  __init = function(self, periods)
    self.periods = periods
  end,

  --- Returns the total duration of the meter progression.
  -- Each period is a {meter, numberOfMeasures} pair.
  duration = function(self)
    local total = 0
    for _, period in ipairs(self.periods) do
      local meter, measures = period[1], period[2]
      total = exact_beats(total + meter:duration() * measures)
    end
    return total
  end,
}

--- Returns the Meter of a TimeSignature, one pulse per lower-number note.
-- Compound signatures stress every third pulse, four-beat ones the first and
-- third, and others the first only.
-- @tparam TimeSignature signature
-- @treturn Meter
function meter_from_time_signature(signature)
  local stress_every = signature.numerator
  if signature:is_compound() then
    stress_every = 3
  elseif signature.numerator == 4 then
    stress_every = 2
  end
  local pulses = List{}
  for i = 0, signature.numerator - 1 do
    local pulse_class = i % stress_every == 0 and StressedPulse
      or UnstressedPulse
    pulses:insert(pulse_class(4 / signature.denominator))
  end
  return Meter(pulses)
end

four_four = Meter(List{StressedPulse(),
                       UnstressedPulse(),
                       StressedPulse(),
                       UnstressedPulse()})

common_meter = four_four

return _M
