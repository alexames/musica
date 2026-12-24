-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Key signatures of scales, for notation and MIDI.
-- @module musica.key_signature

local llx = require 'llx'
local compat = require 'llx.compat'
local mode_module = require 'musica.mode'
local pitch_module = require 'musica.pitch'
local pitch_class = require 'musica.pitch_class'
local scale_module = require 'musica.scale'

require 'musica.modes'

local _ENV, _M = llx.environment.create_module_environment()

local Mode = mode_module.Mode
local Pitch = pitch_module.Pitch
local PitchClass = pitch_class.PitchClass
local Scale = scale_module.Scale
local tointeger = llx.tointeger

-- Each mode with how many more sharps it has than major on the same tonic.
local KEY_MODES = {
  {mode = Mode.major, name = 'major', sharps = 0},
  {mode = Mode.minor, name = 'minor', sharps = -3},
  {mode = Mode.dorian, name = 'dorian', sharps = -2},
  {mode = Mode.phrygian, name = 'phrygian', sharps = -4},
  {mode = Mode.lydian, name = 'lydian', sharps = 1},
  {mode = Mode.mixolydian, name = 'mixolydian', sharps = -1},
  {mode = Mode.locrian, name = 'locrian', sharps = -5},
}

-- The sharps of the major scale on each letter.
local LETTER_SHARPS = {
  [PitchClass.F] = -1, [PitchClass.C] = 0, [PitchClass.G] = 1,
  [PitchClass.D] = 2, [PitchClass.A] = 3, [PitchClass.E] = 4,
  [PitchClass.B] = 5,
}

-- The letters in the order that sharps are added, from no sharps.
local LETTERS_BY_SHARPS = {
  [0] = PitchClass.C, PitchClass.G, PitchClass.D, PitchClass.A,
  PitchClass.E, PitchClass.B, PitchClass.F,
}

local function key_mode_of(mode)
  for _, entry in ipairs(KEY_MODES) do
    if mode.semitone_intervals == entry.mode.semitone_intervals then
      return entry
    end
  end
  local has = {}
  for i = 0, compat.len(mode) - 1 do
    has[tointeger(mode[i])] = true
  end
  return has[3] and not has[4] and KEY_MODES[2] or KEY_MODES[1]
end

--- Returns the key signature of a scale.
-- A mode with no signature of its own, such as harmonic minor, takes that of
-- minor when it has a minor third and no major third, and otherwise of major.
-- @tparam Scale scale
-- @treturn number Sharps, or flats when negative
-- @treturn string Name of the mode, such as "minor" or "dorian"
function key_signature_of(scale)
  local entry = key_mode_of(scale.mode)
  local tonic = scale.tonic
  return LETTER_SHARPS[tonic.pitch_class] + 7 * tonic.accidentals
    + entry.sharps, entry.name
end

--- Returns the scale that has a key signature.
-- @tparam number sharps Sharps, or flats when negative
-- @tparam[opt=false] boolean is_minor
-- @treturn Scale A major or minor scale with its tonic from C4 to B4
function scale_of_key_signature(sharps, is_minor)
  local entry = is_minor and KEY_MODES[2] or KEY_MODES[1]
  local fifths = sharps - entry.sharps
  local letter = LETTERS_BY_SHARPS[fifths % 7]
  return Scale{
    tonic = Pitch{
      pitch_class = letter,
      octave = 4,
      accidentals = math.floor((fifths - LETTER_SHARPS[letter]) / 7 + 0.5),
    },
    mode = entry.mode,
  }
end

return _M
