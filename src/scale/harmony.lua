-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Naming chords, on their own and by their place in a scale.
-- @module musica.harmony

local llx = require 'llx'
local compat = require 'llx.compat'
local chord_module = require 'musica.chord'
local mode_module = require 'musica.mode'
local pitch_module = require 'musica.pitch'
local pitch_interval = require 'musica.pitch_interval'
local quality_module = require 'musica.quality'
local scale_module = require 'musica.scale'

require 'musica.modes'

local _ENV, _M = llx.environment.create_module_environment()

local Chord = chord_module.Chord
local isinstance = llx.isinstance
local List = llx.List
local Mode = mode_module.Mode
local Pitch = pitch_module.Pitch
local interval_of = pitch_interval.interval_of
local PitchInterval = pitch_interval.PitchInterval
local qualities = quality_module.qualities
local quality_of_symbol = quality_module.quality_of_symbol
local Scale = scale_module.Scale
local tointeger = llx.tointeger

----------------------------------------------------------------------
-- Identifying chords
----------------------------------------------------------------------

--- Whether the notes above a root are those of a quality.
-- @param classes A set of semitones above the root, from 0 to 11
-- @param class_count How many there are
-- @param without_fifth Whether the perfect fifth must be missing
local function has_quality(classes, class_count, quality, without_fifth)
  local expected, count = {}, 0
  local has_fifth = false
  for _, interval in ipairs(quality.pitch_intervals) do
    local class = tointeger(interval) % 12
    if without_fifth and class == 7 then
      has_fifth = true
    elseif not expected[class] then
      expected[class] = true
      count = count + 1
      if not classes[class] then return false end
    end
  end
  if without_fifth and not (has_fifth and count >= 3) then return false end
  return count == class_count
end

--- Finds the root and quality of notes that make up a chord.
-- @param numbers MIDI numbers, the lowest first
-- @return The number of a note that is the root, and the quality, or nil
local function find_root(numbers)
  for _, without_fifth in ipairs{false, true} do
    local best_root, best_rank
    for i, root in ipairs(numbers) do
      local classes, class_count = {}, 0
      for _, number in ipairs(numbers) do
        local class = (number - root) % 12
        if not classes[class] then
          classes[class] = true
          class_count = class_count + 1
        end
      end
      for rank, quality in ipairs(qualities) do
        if has_quality(classes, class_count, quality, without_fifth) then
          -- The lowest note is the root if it can be.
          if i == 1 then return root, quality end
          if not best_rank or rank < best_rank then
            best_root, best_rank = root, rank
          end
          break
        end
      end
    end
    if best_root then return best_root, qualities[best_rank] end
  end
  return nil
end

--- Names the chord that some notes form.
-- Inversions and doubled notes are recognized, and so are sevenths and larger
-- chords without their fifth. When notes form more than one chord, such as
-- C E G A (C6 and Am7), the one with the lowest note as its root is chosen, or
-- else the plainest.
-- @tparam List pitches Pitch objects or MIDI numbers, in any order
-- @treturn Chord|nil A chord of exactly these pitches, whose root is at or
-- below the lowest, or nil when they form no chord with a name
-- @usage
-- identify_chord{Pitch.e4, Pitch.g4, Pitch.c5}  -- C major with E in the bass
function identify_chord(pitches)
  local notes = List{}
  for _, pitch in ipairs(pitches) do
    notes:insert({number = tointeger(pitch),
                  pitch = isinstance(pitch, Pitch) and pitch or nil})
  end
  if #notes == 0 then return nil end
  table.sort(notes, function(a, b) return a.number < b.number end)
  local numbers = List{}
  for i, note in ipairs(notes) do numbers[i] = note.number end

  local root_number, quality = find_root(numbers)
  if not root_number then return nil end

  local root
  for _, note in ipairs(notes) do
    if note.pitch and (note.number - root_number) % 12 == 0 then
      root = root or note.pitch
    end
  end
  -- Spelled as a note above C usually is.
  root = root or Pitch.c4 + interval_of(root_number - 60)
  -- Move the root to the highest place that is not above the lowest note.
  root = root + PitchInterval.octave
    * compat.floordiv(numbers[1] - tointeger(root), 12)

  local voicing = List{}
  for i, note in ipairs(notes) do
    if note.pitch then
      voicing[i] = note.pitch - root
    else
      -- Spell a number as the quality does.
      local distance = note.number - tointeger(root)
      for _, interval in ipairs(quality.pitch_intervals) do
        local difference = distance - tointeger(interval)
        if difference % 12 == 0 then
          voicing[i] = interval
            + PitchInterval.octave * compat.floordiv(difference, 12)
          break
        end
      end
    end
  end
  return Chord{root = root, quality = quality, voicing = voicing}
end

----------------------------------------------------------------------
-- Roman numerals
----------------------------------------------------------------------

local NUMERALS = {'I', 'II', 'III', 'IV', 'V', 'VI', 'VII'}

local DEGREE_OF_NUMERAL = {}
for i, numeral in ipairs(NUMERALS) do DEGREE_OF_NUMERAL[numeral] = i - 1 end

-- Figures for inversions: what they stand for, and which inversion.
local FIGURES = {
  {figure = '65', suffix = '7', inversion = 1},
  {figure = '64', suffix = '', inversion = 2},
  {figure = '43', suffix = '7', inversion = 2},
  {figure = '42', suffix = '7', inversion = 3},
  {figure = '6', suffix = '', inversion = 1},
}

local TRIAD_FIGURES = {[0] = '', '6', '64'}
local SEVENTH_FIGURES = {[0] = '7', '65', '43', '42'}

local function check_scale(scale)
  if compat.len(scale) ~= 7 then
    error('Roman numerals need a scale of seven notes', 3)
  end
end

--- Reads a numeral without what it is applied to.
local function read_numeral(scale, text)
  local accidentals, letters, suffix = text:match('^([#b]*)([IViv]+)(.*)$')
  local degree = letters and DEGREE_OF_NUMERAL[letters:upper()]
  local is_lower = letters and letters == letters:lower()
  if not degree or not is_lower and letters ~= letters:upper() then
    return nil
  end

  local inversion = 0
  -- "add6" and "sus4" are not figures.
  if not suffix:find('add6$') then
    for _, entry in ipairs(FIGURES) do
      if suffix:sub(-#entry.figure) == entry.figure then
        suffix = suffix:sub(1, -#entry.figure - 1) .. entry.suffix
        inversion = entry.inversion
        break
      end
    end
  end
  local quality
  if is_lower then quality = quality_of_symbol('m' .. suffix) end
  -- "vii" and "vii7" may be marked as diminished, which is not minor.
  quality = quality or quality_of_symbol(suffix)
  if not quality then return nil end

  local root = scale:to_pitch(degree)
  for accidental in accidentals:gmatch('.') do
    root = root + PitchInterval{number = 0,
                                accidentals = accidental == '#' and 1 or -1}
  end
  return Chord{root = root, quality = quality}:inversion(inversion), is_lower
end

--- Builds a chord from its Roman numeral in a scale.
-- Capitals are major and small letters minor. What follows is as in a chord
-- symbol, with `°` or `o` for diminished, `ø` for half diminished and `+` for
-- augmented, and then a figure for the inversion: 6 and 64, or 65, 43 and 42
-- for a seventh. So `V7` is a dominant seventh, `Imaj7` a major seventh, and
-- `I6` an inversion; an added sixth is `Iadd6`.
--
-- A numeral counts the notes of the scale itself: `VII` in C minor is B flat,
-- and `#vii°` is on B. Sharps and flats before a numeral move its root.
-- After a slash comes the chord that is the tonic for the numeral: `V7/V`.
-- @tparam Scale scale A scale of seven notes
-- @tparam string numeral
-- @treturn Chord
-- @usage
-- chord_of_numeral(Scale{tonic=Pitch.c4, mode=Mode.major}, 'V7')  -- G7
function chord_of_numeral(scale, numeral)
  check_scale(scale)
  local first, target = numeral:match('^([^/]+)/([#b]*[IViv]+)$')
  if first then
    local tonic_chord, is_lower = read_numeral(scale, target)
    if tonic_chord then
      scale = Scale{tonic = tonic_chord.root,
                    mode = is_lower and Mode.harmonic_minor or Mode.major}
    end
    first = tonic_chord and first
  else
    first = numeral
  end
  local result = first and read_numeral(scale, first)
  if not result then
    error('Cannot read the Roman numeral "' .. numeral .. '"', 2)
  end
  return (result)
end

--- Names a chord by its place in a scale.
-- This is the reverse of chord_of_numeral. Inversions of triads and sevenths
-- are written with figures. The bass of any other chord is left out.
-- @tparam Scale scale A scale of seven notes
-- @tparam Chord chord
-- @treturn string|nil The numeral, or nil when the quality has no symbol
function numeral_of_chord(scale, chord)
  check_scale(scale)
  local symbol = chord.quality:symbol()
  if not symbol then return nil end
  local degree = (chord.root - scale.tonic).number % 7
  local natural = scale:to_pitch(degree)
  -- How far the root is from the note of the scale on its letter.
  local shift = chord.root.accidentals - natural.accidentals
  local result = (shift < 0 and 'b' or '#'):rep(math.abs(shift))

  local has_minor_third = false
  for _, interval in ipairs(chord.quality.pitch_intervals) do
    if interval == PitchInterval.minor_third then has_minor_third = true end
  end
  local letters = NUMERALS[degree + 1]
  if has_minor_third then letters = letters:lower() end

  local inversion = 0
  for i, interval in ipairs(chord.quality.pitch_intervals) do
    if (tointeger(interval) - tointeger(chord.voicing[1])) % 12 == 0 then
      inversion = i - 1
    end
  end

  local size = compat.len(chord.quality)
  local suffix = symbol
  if symbol == 'm7b5' then
    suffix = '\195\184' .. '7'
  elseif symbol:sub(1, 3) == 'dim' then
    suffix = '\194\176' .. symbol:sub(4)
  elseif symbol:sub(1, 3) == 'aug' then
    suffix = '+' .. symbol:sub(4)
  elseif has_minor_third and symbol:sub(1, 1) == 'm' then
    suffix = symbol:sub(2)
  end
  if suffix == '6' then
    suffix = 'add6'  -- 6 alone is an inversion
  elseif suffix:sub(-1) == '7' and size == 4 then
    suffix = suffix:sub(1, -2) .. SEVENTH_FIGURES[inversion]
  elseif size == 3 and not suffix:find('%d') then
    suffix = suffix .. TRIAD_FIGURES[inversion]
  end
  return result .. letters .. suffix
end

return _M
