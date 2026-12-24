-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Pitch representation for musical notes.
-- A Pitch represents an absolute musical pitch, combining a pitch class
-- (A-G), octave number, and any accidentals (sharps/flats).
-- Pitches support arithmetic: adding a PitchInterval to a Pitch yields
-- a new Pitch, and subtracting two Pitches yields a PitchInterval.
-- @module musica.pitch

local accidental = require 'musica.accidental'
local llx = require 'llx'
local compat = require 'llx.compat'
local pitch_class = require 'musica.pitch_class'
local pitch_interval = require 'musica.pitch_interval'
local pitch_util = require 'musica.pitch_util'
local tostringf_module = require 'llx.tostringf'

local _ENV, _M = llx.environment.create_module_environment()

local Accidental = accidental.Accidental
local class = llx.class
local isinstance = llx.isinstance
local List = llx.List
local major_pitch_intervals = pitch_util.major_pitch_intervals
local PitchClass = pitch_class.PitchClass
local interval_of = pitch_interval.interval_of
local PitchInterval = pitch_interval.PitchInterval
local tointeger = llx.tointeger
local zip = llx.functional.zip
local tostringf = tostringf_module.tostringf
local styles = tostringf_module.styles

--- The octave number for middle C (C4).
local middle_octave = 4

--- MIDI note numbers for octave 0 of each pitch class.
-- Uses C-based octave numbering (standard scientific pitch notation).
-- C0=12, D0=14, E0=16, F0=17, G0=19, A0=21, B0=23.
-- Middle C is C4 = MIDI 60.
local lowest_pitch_indices = {
  [PitchClass.C] = 12,
  [PitchClass.D] = 14,
  [PitchClass.E] = 16,
  [PitchClass.F] = 17,
  [PitchClass.G] = 19,
  [PitchClass.A] = 21,
  [PitchClass.B] = 23,
}

local ACCIDENTAL_VALUES = {
  ['#'] = 1, b = -1, x = 2,
  ['\226\153\175'] = 1,  -- the sharp sign
  ['\226\153\173'] = -1,  -- the flat sign
}

--- Reads the letter and accidentals that a text starts with.
-- @tparam string text Such as "F#m7"
-- @treturn PitchClass|nil nil when it does not start with a letter from A to G
-- @treturn number Accidentals
-- @treturn string The rest of the text
function read_pitch_class(text)
  local pitch_class = text:match('^[A-G]') and PitchClass[text:sub(1, 1)]
  if not pitch_class then return nil end
  local accidentals = 0
  local position = 2
  while position <= #text do
    local length = ACCIDENTAL_VALUES[text:sub(position, position)] and 1 or 3
    local value = ACCIDENTAL_VALUES[text:sub(position, position + length - 1)]
    if not value then break end
    accidentals = accidentals + value
    position = position + length
  end
  return pitch_class, accidentals, text:sub(position)
end

--- Reads a pitch such as "C4", "F#3", "Bb-1" or "Cx5".
-- Without an octave it is in the octave of middle C.
-- @tparam string text
-- @treturn Pitch
function parse_pitch(text)
  local first = text:sub(1, 1):upper()
  local pitch_class, accidentals, rest = read_pitch_class(first .. text:sub(2))
  if not pitch_class or not (rest == '' or rest:match('^%-?%d+$')) then
    error('Cannot read the pitch "' .. text .. '"', 2)
  end
  return Pitch{pitch_class=pitch_class, accidentals=accidentals,
               octave=rest ~= '' and tointeger(tonumber(rest)) or nil}
end

--- Moves something by a number of semitones, which does not say how to spell
-- the result, and spells it with as few accidentals as possible.
-- @tparam Pitch pitch What it is built on
-- @tparam number semitones
-- @tparam function build Makes the result from a new Pitch
-- @tparam function pitches_of Returns the pitches of a result
-- @return A result of build
function transpose_simply(pitch, semitones, build, pitches_of)
  local usual = interval_of(semitones)
  local best, fewest
  -- The usual interval first, so that it is chosen among equals.
  for _, offset in ipairs{0, 1, -1} do
    local result = build(pitch + PitchInterval{
      number=usual.number + offset, semitone_interval=semitones})
    local count = 0
    for _, each in ipairs(pitches_of(result)) do
      count = count + math.abs(each.accidentals)
    end
    if not fewest or count < fewest then best, fewest = result, count end
  end
  return best
end

--- Represents an absolute musical pitch.
-- A Pitch combines a pitch class (A-G), octave, and accidentals to
-- represent a specific frequency. Pitches can be compared, added to
-- intervals, and converted to/from MIDI note numbers.
-- @type Pitch
Pitch = class 'Pitch' {
  --- Creates a new Pitch.
  -- Can be constructed from pitch_class/octave/accidentals, from a
  -- pitch_index (MIDI-like absolute number), or from a midi_index.
  -- @function Pitch:__init
  -- @tparam Pitch self
  -- @tparam table|string args Table with construction parameters, or the name
  -- of a pitch such as "C4", as for parse_pitch
  -- @tparam[opt] PitchClass args.pitch_class PitchClass (A-G)
  -- @tparam[opt=4] number args.octave Octave number (default: 4 for middle
  -- octave, or the octave nearest args.pitch_index)
  -- @tparam[opt=0] number args.accidentals Number of
  -- semitones sharp (+) or flat (-)
  -- @tparam[opt] number args.pitch_index Absolute pitch as an integer. With
  -- args.pitch_class, spells that pitch from that class; alone, the same as
  -- args.midi_index
  -- @tparam[opt] number args.midi_index MIDI note number (alternative, 0-127)
  -- @usage
  -- local c4 = Pitch{pitch_class=PitchClass.C, octave=4}
  -- local fsharp3 = Pitch{pitch_class=PitchClass.F, octave=3, accidentals=1}
  -- local from_midi = Pitch{midi_index=60}  -- Middle C
  __init = function(self, args)
    if type(args) == 'string' then args = parse_pitch(args) end
    local pitch_class = args.pitch_class
    local octave = args.octave
    local accidentals = args.accidentals or 0
    local pitch_index = args.pitch_index
    local midi_index = args.midi_index
    if pitch_index and not pitch_class then
      midi_index = pitch_index
    end
    if midi_index then
      local pitch_classes = {
        [0] = PitchClass.C, PitchClass.C,
        PitchClass.D, PitchClass.D,
        PitchClass.E,
        PitchClass.F, PitchClass.F,
        PitchClass.G, PitchClass.G,
        PitchClass.A, PitchClass.A,
        PitchClass.B,
      }
      pitch_index = midi_index
      pitch_class = pitch_classes[midi_index % 12]
      -- Octave is calculated from C (C-based octave numbering)
      octave = compat.floordiv(
          midi_index - lowest_pitch_indices[PitchClass.C], 12)
    end
    if not pitch_class then
      error('Pitch requires a pitch_class, a pitch_index or a midi_index', 2)
    end
    if not octave then
      if pitch_index then
        -- The octave whose natural is nearest, so the accidentals are least.
        octave = math.floor(
          (pitch_index - lowest_pitch_indices[pitch_class]) / 12 + 0.5)
      else
        octave = middle_octave
      end
    end
    self.pitch_class = pitch_class
    self.octave = octave
    if pitch_index then
      local natural_pitch =
        lowest_pitch_indices[pitch_class] + (self.octave * 12)
      self.accidentals = pitch_index - natural_pitch
    else
      self.accidentals = accidentals
    end
  end,

  --- The letter and accidentals of the pitch, such as "F#" or "Bb".
  -- @treturn string
  class_name = function(self)
    local sign = self.accidentals < 0 and 'b' or '#'
    return self.pitch_class.name .. sign:rep(math.abs(self.accidentals))
  end,

  --- The name of the pitch, such as "F#3". parse_pitch reads it.
  -- @treturn string
  name = function(self)
    return compat.format('%s%d', self:class_name(), self.octave)
  end,

  --- Moves the pitch by an interval.
  -- @tparam PitchInterval|number interval An interval, which sets the spelling,
  -- or a number of semitones
  -- @treturn Pitch
  transpose = function(self, interval)
    if isinstance(interval, PitchInterval) then return self + interval end
    return transpose_simply(self, interval,
      function(pitch) return pitch end, function(pitch) return {pitch} end)
  end,

  --- Checks if two pitches are enharmonically equivalent.
  -- Two pitches are enharmonic if they sound the same (same MIDI number)
  -- but may be spelled differently (e.g., C# and Db).
  -- @function Pitch:is_enharmonic
  -- @tparam Pitch self
  -- @tparam Pitch other Another Pitch to compare
  -- @treturn boolean true if enharmonically equivalent
  -- @usage
  -- local csharp = Pitch{pitch_class=PitchClass.C, accidentals=1}
  -- local dflat = Pitch{pitch_class=PitchClass.D, accidentals=-1}
  -- csharp:is_enharmonic(dflat)  -- true
  is_enharmonic = function(self, other)
    return tointeger(self) == tointeger(other)
  end,

  --- Converts the pitch to an integer (MIDI note number).
  -- @return MIDI note number (0-127 for standard range)
  __tointeger = function(self)
    return lowest_pitch_indices[self.pitch_class]
           + (self.octave * 12)
           + self.accidentals
  end,

  --- Checks equality of two pitches.
  -- Pitches are equal if they have the same pitch class, octave, and
  -- accidentals (i.e., notational equality). For enharmonic equivalence
  -- (same MIDI number, possibly different spelling), use is_enharmonic.
  -- @function Pitch:__eq
  -- @tparam Pitch self
  -- @tparam Pitch other Another Pitch
  -- @treturn boolean true if notationally equal
  __eq = function(self, other)
    -- compat.equals, since a pitch_class read back from a string is a plain
    -- table, which Lua 5.1 and LuaJIT do not compare through PitchClass.__eq.
    return compat.equals(self.pitch_class, other.pitch_class)
           and self.octave == other.octave
           and self.accidentals == other.accidentals
  end,

  --- Less-than comparison.
  -- Ordered by MIDI note number first, then by pitch class index, then
  -- by accidentals. This gives a total order consistent with __eq:
  -- enharmonic equivalents (e.g., C#4 and Db4) are ordered deterministically.
  -- @function Pitch:__lt
  -- @tparam Pitch self
  -- @tparam Pitch other Another Pitch
  -- @treturn boolean true if self is lower than other
  __lt = function(self, other)
    local self_int = tointeger(self)
    local other_int = tointeger(other)
    if self_int ~= other_int then
      return self_int < other_int
    end
    if self.pitch_class.index ~= other.pitch_class.index then
      return self.pitch_class.index < other.pitch_class.index
    end
    return self.accidentals < other.accidentals
  end,

  --- Less-than-or-equal comparison.
  -- @function Pitch:__le
  -- @tparam Pitch self
  -- @tparam Pitch other Another Pitch
  -- @treturn boolean true if self is lower than or equal to other
  __le = function(self, other)
    return self == other or self < other
  end,

  --- Adds a PitchInterval to this pitch.
  -- @function Pitch:__add
  -- @tparam Pitch self
  -- @tparam PitchInterval pitch_interval The interval to add
  -- @treturn Pitch A new Pitch that is the given interval above this one
  -- @usage
  -- local c4 = Pitch.c4
  -- local e4 = c4 + PitchInterval.major_third
  __add = function(self, pitch_interval)
    local pitch_class = PitchClass[
      (self.pitch_class.index
        + pitch_interval.number - 1) % 7 + 1]
    local octave = math.floor(
      self.octave + (self.pitch_class.index
        + pitch_interval.number - 1) / 7)
    local pitch_index = tointeger(self) + tointeger(pitch_interval)
    return Pitch{pitch_class=pitch_class,
                 octave=octave,
                 pitch_index=pitch_index}
  end,

  --- Subtracts a Pitch or PitchInterval.
  -- If subtracting a Pitch, returns the PitchInterval between them.
  -- If subtracting a PitchInterval, returns a new lower Pitch.
  -- @function Pitch:__sub
  -- @tparam Pitch self
  -- @tparam Pitch|PitchInterval other A Pitch or PitchInterval
  -- @treturn PitchInterval|Pitch PitchInterval (if Pitch)
  -- or Pitch (if PitchInterval)
  -- @usage
  -- local c4 = Pitch.c4
  -- local e4 = Pitch.e4
  -- local interval = e4 - c4  -- major third
  -- local a3 = c4 - PitchInterval.minor_third
  __sub = function(self, other)
    self, other = llx.metamethod_args(Pitch, self, other)
    if isinstance(other, Pitch) then
      local self_pitch_class_octave =
        (self.pitch_class.index - 1) + self.octave * 7
      local other_pitch_class_octave =
        (other.pitch_class.index - 1) + other.octave * 7
      return PitchInterval{
        number=self_pitch_class_octave
          - other_pitch_class_octave,
        semitone_interval=tointeger(self)
          - tointeger(other),
      }
    elseif isinstance(other, PitchInterval) then
      local pitch_class = PitchClass[
        (self.pitch_class.index
          - other.number - 1) % 7 + 1]
      local octave = self.octave + math.floor(
        (self.pitch_class.index
          - other.number - 1) / 7)
      local pitch_index = tointeger(self) - tointeger(other)
      return Pitch{pitch_class=pitch_class,
                   octave=octave,
                   pitch_index=pitch_index}
    else
      error(
        'Pitch.__sub: expected Pitch or PitchInterval,'
          .. ' got ' .. type(other), 2)
    end
  end,

  --- Formats the pitch for the tostringf system.
  -- @function Pitch:__tostringf
  -- @tparam Pitch self
  -- @tparam StringFormatter formatter The StringFormatter to use
  __tostringf = function(self, formatter)
    if lowest_pitch_indices[PitchClass.C] <= tointeger(self)
        and tointeger(self) < 128
        and Accidental.flat <= self.accidentals
        and self.accidentals <= Accidental.sharp then
      local pitch_class_name = self.pitch_class.name:lower()
      local accidental = ''
      if self.accidentals == Accidental.flat then
        accidental = 'flat'
      elseif self.accidentals == Accidental.sharp then
        accidental = 'sharp'
      end
      formatter:module_class_field(
        'musica', 'Pitch',
        pitch_class_name .. accidental .. tostring(self.octave))
      return
    end

    formatter:table_cons{'musica', 'Pitch'} {
      {'pitch_class', self.pitch_class},
      {'octave', self.octave},
      {'accidentals', self.accidentals}
    }
  end,

  --- Returns a string representation of the pitch.
  -- @return String like "Pitch.c4" or "Pitch.fsharp3"
  __tostring = function(self)
    return tostringf(self, styles.abbrev)
  end,
}

-- Generate named pitch constants (Pitch.c4, Pitch.csharp4, etc.)
-- for all pitches in the MIDI range (0-127).
local current_pitch = lowest_pitch_indices[PitchClass.C]
local current_octave = 0
local accidental_args = {
  {suffix='', accidental=Accidental.natural},
  {suffix='flat', accidental=Accidental.flat},
  {suffix='sharp', accidental=Accidental.sharp},
}

local pitch_classes = List{
  PitchClass.C,
  PitchClass.D,
  PitchClass.E,
  PitchClass.F,
  PitchClass.G,
  PitchClass.A,
  PitchClass.B,
}
while current_pitch < 128 do
  for i, pitch_class, interval in zip(pitch_classes, major_pitch_intervals) do
    for unused, args in ipairs(accidental_args) do
      local pitch_name = pitch_class.name:lower()
        .. args.suffix .. current_octave
      Pitch[pitch_name] = Pitch{pitch_class=pitch_class,
                                octave=current_octave,
                                accidentals=args.accidental}
    end
    current_pitch = current_pitch + interval
  end
  current_octave = current_octave + 1
end

return _M
