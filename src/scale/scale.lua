-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Scales: a tonic and a mode, indexed by scale degree from 0.
-- @module musica.scale

local chord = require 'musica.chord'
local direction = require 'musica.direction'
local llx = require 'llx'
local compat = require 'llx.compat'
local mode = require 'musica.mode'
local modes = require 'musica.modes'
local pitch = require 'musica.pitch'
local quality = require 'musica.quality'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local check_arguments = llx.check_arguments
local Chord = chord.Chord
local class = llx.class
local Direction = direction.Direction
local Integer = llx.Integer
local isinstance = llx.isinstance
local List = llx.List
local map = llx.functional.map
local Number = llx.Number
local Mode = mode.Mode
local multi_index = util.multi_index
local Pitch = pitch.Pitch
local Quality = quality.Quality
local range = llx.functional.range
local Schema = llx.Schema
local Table = llx.Table
local transpose_simply = pitch.transpose_simply
local tointeger = llx.tointeger

local ScaleArgs = llx.Schema{
  type=llx.Table,
  properties={
    tonic={type=Pitch},
    mode={type=Mode},
  },
  required={'tonic', 'mode'},
}

Scale = llx.class 'Scale' {
  __init = function(self, arg)
    check_arguments{self=Scale, arg=ScaleArgs}
    self.tonic = arg.tonic
    self.mode = arg.mode

    -- Precompute normalized pitch indices and pitch class set.
    -- These depend only on tonic and mode, which are immutable.
    local octave_interval = tointeger(self.mode:octave_interval())
    local normalized = {}
    local pitch_class_set = {}
    for i=1, compat.len(self.mode) do
      local semitones = tointeger(self.mode[i-1])
      normalized[i] = semitones
      pitch_class_set[semitones % octave_interval] = true
    end
    self._normalized_indices = normalized
    self._pitch_class_set = pitch_class_set
    self._octave_interval = octave_interval
  end,

  get_pitches = function(self)
    check_arguments{self=Scale}
    local result = List{}
    for i=1, compat.len(self.mode) do
      result[i] = self.tonic + self.mode[i-1]
    end
    return result
  end,

  to_pitch = function(self, scale_index)
    check_arguments{self=Scale, scale_index=Integer}
    return self.tonic + self.mode[scale_index]
  end,

  to_pitches = function(self, scale_indices)
    check_arguments{self=Scale, scale_indices=Table}
    return map(function(scale_index)
      return self:to_pitch(scale_index)
    end, List(scale_indices))
  end,

  to_scale_index = function(self, pitch)
    check_arguments{self=Scale, pitch=llx.Union{Pitch, Integer}}
    local pitch_index = tointeger(pitch)
    local pitch_index_offset = pitch_index - tointeger(self.tonic)
    local octave_interval = self._octave_interval
    local offset_modulus = pitch_index_offset % octave_interval
    local offset_octave =
      compat.floordiv(pitch_index_offset, octave_interval)
    local normalized = self._normalized_indices
    for i = 1, #normalized do
      if normalized[i] == offset_modulus then
        return (i - 1) + compat.len(self) * offset_octave
      end
    end
    return nil
  end,

  to_scale_indices = function(self, pitches)
    local result = List{}
    for i, pitch in ipairs(pitches) do
      result[i] = self:to_scale_index(pitch)
    end
    return result
  end,

  --- The scale with the same notes that starts on another degree.
  -- @function Scale:relative
  -- @tparam Scale self
  -- @tparam table args
  -- @tparam[opt] Mode args.mode The mode of the result
  -- @tparam[opt] number args.scale_index Its tonic, as a degree of this scale
  -- from 0. One of the two is needed.
  -- @tparam[opt] Direction args.direction With a mode, Direction.down gives the
  -- tonic below this one instead of above
  -- @treturn Scale
  relative = function(self, args)
    check_arguments{self=Scale,
                    args=Schema{type=Table,
                                properties={scale_index={type=Integer},
                                            mode={type=Mode},
                                            direction={type=Integer}}}}
    local mode = args.mode
    local scale_index = args.scale_index
    local direction = args.direction
    if mode then
      scale_index = self.mode:relative(mode)
      if not scale_index then
        error('Scale:relative: the mode does not have the same notes', 2)
      end
      if direction == Direction.down and scale_index > 0 then
        scale_index = scale_index - compat.len(self)
      end
    elseif scale_index ~= nil then
      mode = self.mode:rotate_left(scale_index)
    else
      error('Scale:relative: a mode or a scale_index is needed', 2)
    end

    local tonic_scale_index =
      self:to_scale_index(tointeger(self.tonic)) + scale_index
    local tonic = self:to_pitch(tonic_scale_index)

    return Scale{tonic=tonic, mode=mode}
  end,

  parallel = function(self, mode)
    check_arguments{self=Scale, mode=Mode}
    return Scale{tonic=self.tonic, mode=mode}
  end,

  --- Returns the same mode on a tonic moved by an interval.
  -- @tparam Scale self
  -- @tparam PitchInterval|number interval An interval or a number of semitones
  -- @treturn Scale
  transpose = function(self, interval)
    local function build(tonic) return Scale{tonic=tonic, mode=self.mode} end
    if isinstance(interval, Number) then
      return transpose_simply(self.tonic, interval, build, Scale.get_pitches)
    end
    return build(self.tonic + interval)
  end,

  --- Whether every pitch of `other` belongs to the scale, in any octave.
  -- @function Scale:contains
  -- @tparam Scale self
  -- @tparam Pitch|number|Chord|Scale|table other A pitch, or something with
  -- several
  -- @treturn boolean
  contains = function(self, other)
    local other_pitch_indices
    if isinstance(other, Number) or isinstance(other, Pitch) then
      other_pitch_indices = List{other}
    elseif isinstance(other, Chord) or isinstance(other, Scale) then
      other_pitch_indices = other:get_pitches()
    elseif isinstance(other, Table) then
      other_pitch_indices = List(other)
    else
      error('Scale:contains: expected a Pitch, a number, a Chord, a Scale'
        .. ' or a list of pitches, got ' .. type(other), 2)
    end

    local octave_interval = self._octave_interval
    local pitch_class_set = self._pitch_class_set
    -- The set holds distances from the tonic, not absolute pitch classes.
    local tonic_index = tointeger(self.tonic)
    for i=1, #other_pitch_indices do
      local pc = (tointeger(other_pitch_indices[i]) - tonic_index)
          % octave_interval
      if not pitch_class_set[pc] then
        return false
      end
    end
    return true
  end,

  __eq = function(self, other)
    return self.tonic == other.tonic and self.mode == other.mode
  end,

  __len = function(self)
    return compat.len(self.mode)
  end,

  __index = multi_index(function(self, index)
    return self.tonic + self.mode[index]
  end),

  __tostring = function(self)
    return compat.format("Scale{tonic=%s, mode=%s}", self.tonic, self.mode)
  end,
}

local FindChordArgs = Schema{
  __name='FindChordArgs',
  type=Table,
  properties={
    scale={type=Scale},
    quality={type=Quality},
    nth={type=Integer},
    direction={type=Integer},
    scale_indices={type=List},
    max_octaves={type=Integer},
  },
  required={'scale', 'quality'},
}

-- Whether two qualities have the same intervals in semitones, however spelled.
local function sounds_like(a, b)
  local a_intervals, b_intervals = a.pitch_intervals, b.pitch_intervals
  if #a_intervals ~= #b_intervals then return false end
  for i = 1, #a_intervals do
    if tointeger(a_intervals[i]) ~= tointeger(b_intervals[i]) then
      return false
    end
  end
  return true
end

--- Finds a chord of a quality among the chords of a scale.
-- Chords match by sound: a scale without seven notes cannot spell every triad
-- in thirds, so C E Ab in a whole-tone scale is an augmented triad.
-- @tparam table args scale, quality, nth (from 0), direction, scale_indices
-- (default 0, 2, 4) and max_octaves
-- @treturn Chord The chord, or nil when there is none
function find_chord(args)
  check_arguments{args=FindChordArgs}
  local scale = args.scale
  local quality = args.quality
  local nth = args.nth or 0
  local direction = args.direction or Direction.up
  local relative_scale_indices = args.scale_indices or List{0, 2, 4}
  local max_octaves = args.max_octaves or 10
  local number_found = 0
  -- Search one octave at a time.
  local start = 0
  local finish = direction * compat.len(scale)
  local octaves_searched = 0
  while octaves_searched < max_octaves do
    for i, root_scale_index in range(start, finish, direction) do
      local absolute_scale_indices =
        map(function(scale_index)
          return scale_index + root_scale_index
        end, relative_scale_indices)
      local test_quality = Quality{pitches=scale[absolute_scale_indices]}

      if sounds_like(test_quality, quality) then
        if number_found == nth then
          return Chord{root=scale:to_pitch(root_scale_index),
                       quality=quality}
        end
        number_found = number_found + 1
      end
    end
    start = start + direction * compat.len(scale)
    finish = finish + direction * compat.len(scale)
    octaves_searched = octaves_searched + 1
    -- If after one full octave there have not been any matches,
    -- there won't be any matches going forward either. We should
    -- return nil. If there was at least one match though, we should
    -- keep searching until we find the nth match
    if number_found == 0 then
      return nil
    end
  end
  return nil
end

return _M
