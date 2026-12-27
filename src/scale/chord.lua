-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Chord representation and operations.
-- A Chord consists of a root pitch and a quality (the pattern of intervals),
-- and a voicing: the notes as they are played, which an inversion or another
-- bass changes while the root and quality stay.
-- Chords can be constructed from explicit pitches or from a root and quality.
-- Supports inversions, arpeggiation, and pitch extraction.
-- @module musica.chord

local llx = require 'llx'
local compat = require 'llx.compat'
local dynamics = require 'musica.dynamics'
local figure = require 'musica.figure'
local note = require 'musica.note'
local pitch = require 'musica.pitch'
local pitch_interval = require 'musica.pitch_interval'
local quality = require 'musica.quality'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local Any = llx.Any
local check_arguments = llx.check_arguments
local class = llx.class
local Dynamic = dynamics.Dynamic
local Figure = figure.Figure
local isinstance = llx.isinstance
local Function = llx.Function
local Integer = llx.Integer
local List = llx.List
local map = llx.functional.map
local multi_index = util.multi_index
local Note = note.Note
local Number = llx.Number
local Optional = llx.Optional
local Pitch = pitch.Pitch
local PitchInterval = pitch_interval.PitchInterval
local Quality = quality.Quality
local quality_of_symbol = quality.quality_of_symbol
local read_pitch_class = pitch.read_pitch_class
local tointeger = llx.tointeger
local transpose_simply = pitch.transpose_simply
local range = llx.functional.range
local Schema = llx.Schema
local Table = llx.Table
local Union = llx.Union

--- Schema for constructing a chord from explicit pitches.
local ChordByPitches = Schema{
  __name='ChordByPitches',
  type=Table,
  properties={
    pitches={
      type=List,
      items={type=Pitch},
    },
  },
  required={'pitches'},
}

--- Schema for constructing a chord from root and quality.
local ChordByRootQuality = Schema{
  __name='ChordByRootQuality',
  type=Table,
  properties={
    root={type=Pitch},
    quality={type=Quality},
    voicing={type=List, items={type=PitchInterval}},
  },
  required={'root'},
}

--- Combined schema for chord construction arguments.
local ChordArgs = Schema{
  __name='ChordArgs',
  type=Union{ChordByPitches, ChordByRootQuality},
}

--- Represents a musical chord.
-- A chord is defined by its root pitch and quality (the pattern of intervals
-- that define the chord type, e.g., major, minor, diminished). Its `bass` is
-- the lowest pitch, and `voicing` lists the intervals from the root to each
-- pitch.
-- @type Chord
Chord = class 'Chord' {
  --- Creates a new Chord.
  -- Can be constructed either from a list of pitches
  -- or from a root and quality.
  -- @function Chord:__init
  -- @tparam Chord self
  -- @tparam table|string args Construction arguments, or a chord symbol such as
  -- "Cm7", as for parse_chord
  -- @tparam[opt] List args.pitches List of Pitch objects
  -- (derives root and quality)
  -- @tparam[opt] Pitch args.root Root Pitch of the chord
  -- @tparam[opt] Quality args.quality Quality defining the
  -- chord type (default: major)
  -- @tparam[opt] List args.voicing Intervals from the root to each pitch, the
  -- lowest first (default: those of the quality)
  -- @usage
  -- local c_major = Chord{root=Pitch.c4, quality=Quality.major}
  -- local from_pitches = Chord{pitches=List{Pitch.c4, Pitch.e4, Pitch.g4}}
  __init = function(self, args)
    if type(args) == 'string' then args = parse_chord(args) end
    check_arguments{self=Chord, args=ChordArgs}
    if args.pitches and #args.pitches == 0
        or args.voicing and #args.voicing == 0 then
      error('Chord: a chord needs at least one pitch', 2)
    end
    if args.pitches then
      local pitches = List(args.pitches)
      table.sort(pitches)
      self.root = pitches[1]
      self.quality = Quality{pitches=pitches}
    else
      self.root = args.root
      self.quality = args.quality or Quality.major
    end
    -- A copy, so that changing the voicing does not change the quality, which
    -- other chords share.
    self.voicing = List(args.voicing or self.quality.pitch_intervals)
    self.bass = self.root + self.voicing[1]
  end,

  --- Gets all pitches in the chord.
  -- @return List of Pitch objects
  get_pitches = function(self)
    check_arguments{self=Chord}
    return self:to_pitches(List(range(0, compat.len(self))))
  end,

  --- Gets the chord's quality.
  -- @return Quality object
  get_quality = function(self)
    check_arguments{self=Chord}
    return self.quality
  end,

  --- Converts a chord index to a pitch.
  -- @function Chord:to_pitch
  -- @tparam Chord self
  -- @tparam number chord_index Zero-based index into the chord
  -- @treturn Pitch Pitch at that index
  to_pitch = function(self, chord_index)
    check_arguments{self=Chord, chord_index=Integer}
    return self.root + self.voicing[chord_index + 1]
  end,

  --- Converts multiple chord indices to pitches.
  -- @function Chord:to_pitches
  -- @tparam Chord self
  -- @tparam List scale_indices List of zero-based indices
  -- @treturn List List of Pitch objects
  to_pitches = function(self, scale_indices)
    check_arguments{self=Chord,
                    scale_indices=Schema{type=List,
                                         items={type=Integer}}}
    return map(function(scale_index)
      return self:to_pitch(scale_index)
    end, scale_indices)
  end,

  --- Gets a pitch at an extended index (wrapping through octaves).
  -- Indices beyond the chord size wrap around with octave transposition.
  -- @function Chord:to_extended_pitch
  -- @tparam Chord self
  -- @tparam number chord_index The extended index
  -- @tparam[opt] PitchInterval extension_interval Interval
  -- for octave extension (default: octave)
  -- @treturn Pitch Pitch at the extended index
  to_extended_pitch = function(self, chord_index, extension_interval)
    check_arguments{self=Chord,
                    chord_index=Integer,
                    extension_interval=Optional{PitchInterval}}
    local extension_interval = extension_interval or PitchInterval.octave
    return self.root + util.extended_index(chord_index,
                                           self.voicing,
                                           extension_interval)
  end,

  --- Converts multiple extended indices to pitches.
  -- @function Chord:to_extended_pitches
  -- @tparam Chord self
  -- @tparam List chord_indices List of extended indices
  -- @tparam[opt] PitchInterval extension_interval Interval
  -- for octave extension (default: octave)
  -- @treturn List List of Pitch objects
  to_extended_pitches = function(self, chord_indices, extension_interval)
    check_arguments{self=Chord,
                    chord_indices=Schema{type=Any, items={type=Integer}},
                    extension_interval=Optional{PitchInterval}}
    extension_interval = extension_interval or PitchInterval.octave
    return map(function(chord_index)
      return self:to_extended_pitch(chord_index, extension_interval)
    end, chord_indices)
  end,

  --- Creates an inversion of the chord.
  -- An inversion moves the lowest n notes up by an octave. The root and quality
  -- stay the same.
  -- @function Chord:inversion
  -- @tparam Chord self
  -- @tparam number n The inversion number
  -- (0 = root position, 1 = first inversion, etc.)
  -- @tparam[opt] PitchInterval octave_interval Interval
  -- for octave (default: PitchInterval.octave)
  -- @treturn Chord New Chord in the specified inversion
  -- @usage
  -- local c_major = Chord{root=Pitch.c4, quality=Quality.major}
  -- local first_inv = c_major:inversion(1)  -- E in bass
  inversion = function(self, n, octave_interval)
    check_arguments{self=Chord,
                    n=Integer,
                    octave_interval=Optional{PitchInterval}}
    octave_interval = octave_interval or PitchInterval.octave
    local length = compat.len(self)
    local voicing = List{}
    for i = 1, length do
      local index = n + i - 1
      voicing[i] = self.voicing[index % length + 1]
        + octave_interval * compat.floordiv(index, length)
    end
    -- In a chord wider than an octave, what was moved up can still be below
    -- the new bass.
    local bass = voicing[1]
    if tointeger(octave_interval) > 0 then
      for i = 2, length do
        while voicing[i] < bass do
          voicing[i] = voicing[i] + octave_interval
        end
      end
    end
    table.sort(voicing)
    return Chord{root=self.root, quality=self.quality, voicing=voicing}
  end,

  --- Moves the chord by an interval.
  -- @tparam Chord self
  -- @tparam PitchInterval|number interval An interval or a number of semitones
  -- @treturn Chord
  transpose = function(self, interval)
    local function build(root)
      return Chord{root=root, quality=self.quality, voicing=self.voicing}
    end
    if isinstance(interval, Number) then
      return transpose_simply(self.root, interval, build, Chord.get_pitches)
    end
    return build(self.root + interval)
  end,

  --- The chord symbol, such as "Cm7" or "C/E". parse_chord reads it.
  -- It names the bass but not other notes added to the chord.
  -- @tparam Chord self
  -- @treturn string|nil nil when the quality has no name
  symbol = function(self)
    local quality_symbol = self.quality:symbol()
    if not quality_symbol then return nil end
    local result = self.root:class_name() .. quality_symbol
    if tointeger(self.voicing[1]) % 12 ~= 0 then
      result = result .. '/' .. self.bass:class_name()
    end
    return result
  end,

  --- Spreads the chord out: moves some of its notes up by an octave.
  -- @function Chord:open
  -- @tparam Chord self
  -- @tparam[opt={2}] table positions Which notes, from 1 for the lowest. The
  -- default makes C E G into C G E.
  -- @treturn Chord
  open = function(self, positions)
    return self:_move(positions or {2}, PitchInterval.octave)
  end,

  --- Moves notes down by an octave, counted from the top: drop{2} is the
  -- "drop 2" voicing of jazz.
  -- @function Chord:drop
  -- @tparam Chord self
  -- @tparam table positions Which notes, from 1 for the highest
  -- @treturn Chord
  drop = function(self, positions)
    local from_bottom = {}
    for i, position in ipairs(positions) do
      from_bottom[i] = #self.voicing + 1 - position
    end
    return self:_move(from_bottom, PitchInterval.octave * -1)
  end,

  _move = function(self, positions, interval)
    local voicing = List(self.voicing)
    for _, position in ipairs(positions) do
      if position < 1 or position > #voicing or position % 1 ~= 0 then
        error('Chord: positions go from 1 to ' .. #voicing, 3)
      end
      voicing[position] = voicing[position] + interval
    end
    table.sort(voicing)
    return Chord{root=self.root, quality=self.quality, voicing=voicing}
  end,

  --- Checks if the chord contains a specific pitch.
  -- @function Chord:contains
  -- @tparam Chord self
  -- @tparam Pitch pitch The Pitch to check
  -- @treturn boolean true if the chord contains the pitch
  contains = function(self, pitch)
    check_arguments{self=Chord, pitch=Pitch}
    return self:get_pitches():contains(pitch)
  end,

  --- Checks equality of two chords.
  -- @function Chord:__eq
  -- @tparam Chord self
  -- @tparam Chord other Another Chord
  -- @treturn boolean true if root and quality are equal
  __eq = function(self, other)
    check_arguments{self=Chord, other=Chord}
    return self.root == other.root
           and self.quality == other.quality
           and self.voicing == other.voicing
  end,

  __lt = function(self, other)
    check_arguments{self=Chord, other=Chord}
    if self.root ~= other.root then
      return self.root < other.root
    end
    if self.quality ~= other.quality then
      return self.quality < other.quality
    end
    for i = 1, math.min(#self.voicing, #other.voicing) do
      if self.voicing[i] ~= other.voicing[i] then
        return self.voicing[i] < other.voicing[i]
      end
    end
    return #self.voicing < #other.voicing
  end,

  __le = function(self, other)
    return self == other or self < other
  end,

  --- Combines chords or adds a bass note (slash chord).
  -- The root and quality stay those of this chord.
  -- @function Chord:__div
  -- @tparam Chord self
  -- @tparam Pitch|Chord other A Pitch (for slash chord) or another Chord
  -- @treturn Chord New Chord with all of the pitches
  -- @usage
  -- local c_over_g = c_major / Pitch.g3  -- C/G slash chord
  __div = function(self, other)
    check_arguments{self=Chord, other=Union{Pitch,Chord}}
    local other_pitches
    if isinstance(other, Pitch) then
      other_pitches = List{other}
    else
      other_pitches = other:get_pitches()
    end

    local voicing = List(self.voicing)
    for _, pitch in ipairs(other_pitches) do
      voicing:insert(pitch - self.root)
    end
    table.sort(voicing)
    return Chord{root=self.root, quality=self.quality, voicing=voicing}
  end,

  --- Returns the number of notes in the chord.
  -- @return Number of pitches
  __len = function(self)
    check_arguments{self=Chord}
    return #self.voicing
  end,

  --- Allows indexing the chord to get pitches.
  -- @param index Zero-based index
  -- @return Pitch at that index
  __index = multi_index(function(self, index)
    return self:to_pitch(index)
  end),

  --- Returns a string representation of the chord.
  -- @return String like "Chord{root=Pitch.c4, quality=Quality.major}"
  __tostring = function(self)
    check_arguments{self=Chord}
    if self.voicing ~= self.quality.pitch_intervals then
      return compat.format('Chord{root=%s, quality=%s, voicing=%s}',
                           self.root, self.quality, self.voicing)
    end
    return compat.format('Chord{root=%s, quality=%s}', self.root, self.quality)
  end,
}

--- Reads a chord symbol such as "C", "F#m7b5" or "Bbmaj7/D".
-- A bass that belongs to the chord makes an inversion. Any other goes below the
-- root.
-- @tparam string text
-- @tparam[opt=4] number octave The octave of the root
-- @treturn Chord
function parse_chord(text, octave)
  local body, bass_text = text:match('^(.+)/([A-G][^/]*)$')
  body = body or text
  local pitch_class, accidentals, symbol = read_pitch_class(body)
  local quality = pitch_class and quality_of_symbol(symbol)
  if not quality then
    error('Cannot read the chord "' .. text .. '"', 2)
  end
  local root = Pitch{pitch_class=pitch_class, accidentals=accidentals,
                     octave=octave}
  local chord = Chord{root=root, quality=quality}
  if not bass_text then return chord end

  local bass_class, bass_accidentals, rest = read_pitch_class(bass_text)
  if rest ~= '' then
    error('Cannot read the chord "' .. text .. '"', 2)
  end
  local bass = Pitch{pitch_class=bass_class, accidentals=bass_accidentals,
                     octave=root.octave}
  for i, interval in ipairs(quality.pitch_intervals) do
    if (tointeger(root) + tointeger(interval) - tointeger(bass)) % 12 == 0 then
      return chord:inversion(i - 1)
    end
  end
  while bass > root do bass = bass - PitchInterval.octave end
  return chord / bass
end

--- Creates an arpeggiated figure from a chord.
-- Generates a sequence of notes playing the chord tones in order.
-- @param args Arpeggiation parameters
-- @param args.chord The Chord to arpeggiate
-- @param args.duration Note duration (default: 1.0)
-- @param args.time_step Time between notes (default: same as duration)
-- @param args.volume Note volume, a number or a Dynamic
-- @param args.index_pattern List or iterator, such as range(-3, 3), of chord
-- indices; 0 is the root
-- @param args.index_pattern_fn Function that takes the number of notes and
-- returns a list or iterator of chord indices (default: 0, 1, 2, ...)
-- @param args.count Number of notes if using pattern function (default: the
-- number of notes in the chord)
-- @param args.figure_duration Total duration of the figure
-- @param args.extension_interval Interval for extending beyond chord size
-- @return Figure containing the arpeggiated notes
-- @usage
-- local arp = arpeggiate{chord=c_major, duration=0.25, time_step=0.25}
function arpeggiate(args)
  check_arguments{
    args=Schema{
      type=Table,
      properties={
        chord={type=Chord},
        duration={type=Number},
        index_pattern_fn={type=Function},
        index_pattern={type=Union{Table,Function}},
        time_step={type=Number},
        volume={type=Union{Number,Dynamic}},
        count={type=Integer},
        figure_duration={type=Number},
        extension_interval={type=PitchInterval},
      }
    }
  }
  local chord = args.chord
  local duration = args.duration or 1.0
  local index_pattern = args.index_pattern
  local time_step = args.time_step or duration
  local volume = args.volume
  local figure_duration = args.figure_duration
  local extension_interval = args.extension_interval or PitchInterval.octave

  local index_pattern_fn = args.index_pattern_fn
  if not index_pattern then
    local count = args.count or compat.len(chord)
    if index_pattern_fn then
      index_pattern = index_pattern_fn(count)
    else
      index_pattern = range(0, count)
    end
  end

  local pitches =
    chord:to_extended_pitches(List(index_pattern), extension_interval)
  local notes = List{}
  for i, pitch in ipairs(pitches) do
    notes[i] = Note{
      pitch=pitch, time=(i - 1) * time_step,
      duration=duration, volume=volume,
    }
  end

  if figure_duration == nil then
    figure_duration = 0
    for i, note in ipairs(notes) do
      if note:finish() > figure_duration then
        figure_duration = note:finish()
      end
    end
  end
  return Figure{duration=figure_duration, notes=notes}
end

return _M
