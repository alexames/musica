-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

local accidental = require 'musica.accidental'
local interval_quality = require 'musica.interval_quality'
local llx = require 'llx'
local compat = require 'llx.compat'
local pitch_class = require 'musica.pitch_class'
local pitch_util = require 'musica.pitch_util'

local _ENV, _M = llx.environment.create_module_environment()

local Accidental = accidental.Accidental
local check_arguments = llx.check_arguments
local IntervalQuality = interval_quality.IntervalQuality
local isinstance = llx.isinstance
local List = llx.List
local major_pitch_indices = pitch_util.major_pitch_indices
local Number = llx.Number
local PitchClass = pitch_class.PitchClass
local tointeger = llx.tointeger

local PitchIntervalArgs = llx.Schema{
  __name='PitchIntervalArgs',
  type=llx.Table,
  properties={
    number={type=llx.Integer},
    quality={type=llx.Any}, -- need to handle circular dependencies better.
    semitone_interval={type=llx.Integer},
    accidentals={type=llx.Integer},
  }
}

PitchInterval = llx.class 'PitchInterval' {
  __init = function(self, args)
    local number = args.number
    local quality = args.quality
    local semitone_interval = args.semitone_interval
    local accidentals = args.accidentals or 0

    self.number = number
    if quality then
      self.accidentals = self:_quality_to_accidental(quality)
    elseif semitone_interval then
      self.accidentals = semitone_interval - self:_number_to_semitones()
    else
      self.accidentals = accidentals
    end
  end,

  is_perfect = function(self)
    check_arguments{self=PitchInterval}
    return PitchInterval.perfect_intervals:contains(self.number % 7)
  end,

  is_enharmonic = function(self, other)
    check_arguments{self=PitchInterval, other=PitchInterval}
    return tointeger(self) == tointeger(other)
  end,

  _number_to_semitones = function(self)
    return major_pitch_indices[self.number]
  end,

  _quality_to_accidental = function(self, quality)
    local result
    if self:is_perfect() then
      if quality == IntervalQuality.diminished then
        result = Accidental.flat
      elseif quality == IntervalQuality.perfect then
        result = Accidental.natural
      elseif quality == IntervalQuality.augmented then
        result = Accidental.sharp
      end
    else
      if quality == IntervalQuality.diminished then
        result = 2 * Accidental.flat
      elseif quality == IntervalQuality.minor then
        result = Accidental.flat
      elseif quality == IntervalQuality.major then
        result = Accidental.natural
      elseif quality == IntervalQuality.augmented then
        result = Accidental.sharp
      end
    end
    assert(result ~= nil,
           compat.format('invalid quality %s for %s interval',
                         tostring(quality),
                         self:is_perfect() and 'perfect' or 'imperfect'))
    return result
  end,

  __add = function(self, other)
    check_arguments{
      self=PitchInterval,
      other=llx.Any --[[Union{Pitch,PitchInterval]]
    }
    self, other = llx.metamethod_args(PitchInterval, self, other)
    if isinstance(other, PitchInterval) then
      -- If we are adding to another PitchInterval,
      -- the result is a PitchInterval.
      return PitchInterval{
        number=self.number + other.number,
        semitone_interval=tointeger(self) + tointeger(other)}
    else
      -- If we are adding to a Pitch (or other type with __add), delegate.
      return other + self
    end
  end,

  __sub = function(self, other)
    check_arguments{self=PitchInterval, other=PitchInterval}
    return PitchInterval{number=self.number - other.number,
                         semitone_interval=tointeger(self) - tointeger(other)}
  end,

  __mul = function(self, coefficient)
    self, coefficient = llx.metamethod_args(PitchInterval, self, coefficient)
    check_arguments{self=PitchInterval, coefficient=llx.Integer}
    return PitchInterval{number=coefficient * self.number,
                         semitone_interval=coefficient * tointeger(self)}
  end,

  __eq = function(self, other)
    check_arguments{self=PitchInterval, other=PitchInterval}
    return self.number == other.number and self.accidentals == other.accidentals
  end,

  --- Less-than comparison.
  -- Ordered by semitone value first, then by interval number for
  -- enharmonic distinctions (e.g., augmented second < minor third).
  __lt = function(self, other)
    check_arguments{self=PitchInterval, other=PitchInterval}
    local self_int = tointeger(self)
    local other_int = tointeger(other)
    if self_int ~= other_int then
      return self_int < other_int
    end
    return self.number < other.number
  end,

  --- Less-than-or-equal comparison.
  __le = function(self, other)
    check_arguments{self=PitchInterval, other=PitchInterval}
    return self == other or self < other
  end,

  __tointeger = function(self)
    check_arguments{self=PitchInterval}
    return self:_number_to_semitones() + self.accidentals
  end,

  __reprPerfectQualities={[-1]="diminished", [0]="perfect", [1]="augmented"},
  __reprImperfectQualities={
    [-2]="diminished", [-1]="minor",
    [0]="major", [1]="augmented",
  },
  __reprNumbers={
    [0]="unison", "second", "third", "fourth",
    "fifth", "sixth", "seventh", "octave",
  },

  __tostring = function(self)
    check_arguments{self=PitchInterval}
    if self.number == 0 and self.accidentals == 0 then
      return "PitchInterval.unison"
    elseif self.number == 7 and self.accidentals == 0 then
      return "PitchInterval.octave"
    elseif 0 <= self.number and self.number <= 7 then
      if self:is_perfect() then
        if (-1 <= self.accidentals) and (self.accidentals <= 1) then
          return ("PitchInterval."
                  .. PitchInterval.__reprPerfectQualities[self.accidentals]
                  .. '_'
                  .. PitchInterval.__reprNumbers[self.number])
        end
      else
        if (-2 <= self.accidentals) and (self.accidentals <= 1) then
          return ("PitchInterval."
                  .. PitchInterval.__reprImperfectQualities[self.accidentals]
                  .. '_'
                  .. PitchInterval.__reprNumbers[self.number])
        end
      end
    end
    return compat.format('PitchInterval{number=%s,accidentals=%s}',
                         self.number, self.accidentals)
  end,

  half     = 1,
  halfstep = 1,
  halftone = 1,
  semitone = 1,

  whole     = 2,
  wholestep = 2,
  wholetone = 2,

  perfect_intervals = List{0, 3, 4},
  imperfect_intervals = List{1, 2, 5, 6},
}

-- The interval number (0 = unison) that usually spells each distance in
-- semitones: C, Db, D, Eb, E, F, F#, G, Ab, A, Bb, B above a C.
local USUAL_NUMBERS = {[0]=0, 1, 1, 2, 2, 3, 3, 4, 5, 5, 6, 6}

--- The interval that a number of semitones usually makes, such as a minor
-- third for 3. A PitchInterval is returned as it is.
-- @tparam number|PitchInterval value
-- @treturn PitchInterval
function interval_of(value)
  if isinstance(value, PitchInterval) then return value end
  if type(value) ~= 'number' or value % 1 ~= 0 then
    error('Expected a PitchInterval or a whole number of semitones, got '
      .. tostring(value), 2)
  end
  return PitchInterval{
    number=USUAL_NUMBERS[value % 12] + 7 * compat.floordiv(value, 12),
    semitone_interval=value}
end

local IQ = IntervalQuality

PitchInterval.unison = PitchInterval{
  number=0, quality=IQ.perfect}
PitchInterval.augmented_unison = PitchInterval{
  number=0, quality=IQ.augmented}

PitchInterval.diminished_second = PitchInterval{
  number=1, quality=IQ.diminished}
PitchInterval.minor_second = PitchInterval{
  number=1, quality=IQ.minor}
PitchInterval.major_second = PitchInterval{
  number=1, quality=IQ.major}
PitchInterval.augmented_second = PitchInterval{
  number=1, quality=IQ.augmented}

PitchInterval.diminished_third = PitchInterval{
  number=2, quality=IQ.diminished}
PitchInterval.minor_third = PitchInterval{
  number=2, quality=IQ.minor}
PitchInterval.major_third = PitchInterval{
  number=2, quality=IQ.major}
PitchInterval.augmented_third = PitchInterval{
  number=2, quality=IQ.augmented}

PitchInterval.diminished_fourth = PitchInterval{
  number=3, quality=IQ.diminished}
PitchInterval.perfect_fourth = PitchInterval{
  number=3, quality=IQ.perfect}
PitchInterval.augmented_fourth = PitchInterval{
  number=3, quality=IQ.augmented}

PitchInterval.diminished_fifth = PitchInterval{
  number=4, quality=IQ.diminished}
PitchInterval.perfect_fifth = PitchInterval{
  number=4, quality=IQ.perfect}
PitchInterval.augmented_fifth = PitchInterval{
  number=4, quality=IQ.augmented}

PitchInterval.diminished_sixth = PitchInterval{
  number=5, quality=IQ.diminished}
PitchInterval.minor_sixth = PitchInterval{
  number=5, quality=IQ.minor}
PitchInterval.major_sixth = PitchInterval{
  number=5, quality=IQ.major}
PitchInterval.augmented_sixth = PitchInterval{
  number=5, quality=IQ.augmented}

PitchInterval.diminished_seventh = PitchInterval{
  number=6, quality=IQ.diminished}
PitchInterval.minor_seventh = PitchInterval{
  number=6, quality=IQ.minor}
PitchInterval.major_seventh = PitchInterval{
  number=6, quality=IQ.major}
PitchInterval.augmented_seventh = PitchInterval{
  number=6, quality=IQ.augmented}

PitchInterval.diminished_octave = PitchInterval{
  number=7, quality=IQ.diminished}
PitchInterval.octave = PitchInterval{
  number=7, quality=IQ.perfect}

return _M
