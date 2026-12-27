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

-- How far each quality is from the major or perfect interval, by the letter in
-- the short name of an interval.
local PERFECT_LETTERS = {[-2]='dd', [-1]='d', [0]='P', [1]='A', [2]='AA'}
local IMPERFECT_LETTERS =
  {[-3]='dd', [-2]='d', [-1]='m', [0]='M', [1]='A', [2]='AA'}

--- Reads the name of an interval such as "P5", "m3", "A4", "M9" or "-m2".
-- The letters are P for perfect, M for major, m for minor, A for augmented and
-- d for diminished. A minus sign makes the interval go down.
-- @tparam string text
-- @treturn PitchInterval
function parse_interval(text)
  local sign, letters, number = text:match('^(%-?)([PMmAd]+)(%d+)$')
  number = tonumber(number)
  if number and number >= 1 and number < 1000 then
    -- An integer, where Lua has them.
    number = tointeger(number) - 1
    local names = PitchInterval.perfect_intervals:contains(number % 7)
      and PERFECT_LETTERS or IMPERFECT_LETTERS
    for accidentals, name in pairs(names) do
      if name == letters then
        local interval = PitchInterval{number=number, accidentals=accidentals}
        return sign == '-' and interval * -1 or interval
      end
    end
  end
  error('Cannot read the interval "' .. text .. '"', 2)
end

--- The distance between two pitches, in letters and in semitones.
-- @type PitchInterval
PitchInterval = llx.class 'PitchInterval' {
  --- Constructor.
  -- @function PitchInterval:__init
  -- @tparam PitchInterval self
  -- @tparam table|string args A name such as "m3", as for parse_interval, or:
  -- @tparam number args.number Letters between the pitches: 0 is a unison
  -- @tparam[opt] IntervalQuality args.quality
  -- @tparam[opt] number args.semitone_interval Semitones between the pitches
  -- @tparam[opt=0] number args.accidentals Semitones more than the major or
  -- perfect interval has
  __init = function(self, args)
    if type(args) == 'string' then
      local interval = parse_interval(args)
      self.number, self.accidentals = interval.number, interval.accidentals
      return
    end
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

  --- Whether the interval goes down.
  is_descending = function(self)
    if self.number ~= 0 then return self.number < 0 end
    return self.accidentals < 0
  end,

  --- The short name of the interval, such as "P5", "m3" or "-M2".
  -- parse_interval reads it.
  -- @treturn string|nil nil when it is more than doubly augmented or diminished
  name = function(self)
    if self:is_descending() then
      local name = (self * -1):name()
      return name and '-' .. name
    end
    local names = self:is_perfect() and PERFECT_LETTERS or IMPERFECT_LETTERS
    local letters = names[self.accidentals]
    return letters and compat.format('%s%d', letters, self.number + 1)
  end,

  --- The interval without the octaves that it can do without: a ninth becomes
  -- a second, and an octave stays an octave.
  -- @treturn PitchInterval
  simple = function(self)
    if self:is_descending() then return (self * -1):simple() * -1 end
    local octaves = compat.floordiv(self.number, 7)
    if self.number > 0 and self.number % 7 == 0 then octaves = octaves - 1 end
    return self - PitchInterval.octave * octaves
  end,

  --- What is left to an octave above the simple interval: a third becomes a
  -- sixth, and major becomes minor.
  -- @treturn PitchInterval
  inversion = function(self)
    if self:is_descending() then return (self * -1):inversion() * -1 end
    return PitchInterval.octave - self:simple()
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
PitchInterval.augmented_octave = PitchInterval{
  number=7, quality=IQ.augmented}

PitchInterval.minor_ninth = PitchInterval{
  number=8, quality=IQ.minor}
PitchInterval.major_ninth = PitchInterval{
  number=8, quality=IQ.major}
PitchInterval.augmented_ninth = PitchInterval{
  number=8, quality=IQ.augmented}
PitchInterval.minor_tenth = PitchInterval{
  number=9, quality=IQ.minor}
PitchInterval.major_tenth = PitchInterval{
  number=9, quality=IQ.major}
PitchInterval.perfect_eleventh = PitchInterval{
  number=10, quality=IQ.perfect}
PitchInterval.augmented_eleventh = PitchInterval{
  number=10, quality=IQ.augmented}
PitchInterval.perfect_twelfth = PitchInterval{
  number=11, quality=IQ.perfect}
PitchInterval.minor_thirteenth = PitchInterval{
  number=12, quality=IQ.minor}
PitchInterval.major_thirteenth = PitchInterval{
  number=12, quality=IQ.major}

return _M
