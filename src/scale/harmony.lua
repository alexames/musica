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
local common_quality_count = quality_module.common_quality_count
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

--- Whether every note is spelled as in a quality above a root.
local function is_spelled_as(notes, root, quality)
  local spelled = {}
  for _, interval in ipairs(quality.pitch_intervals) do
    spelled[interval.number % 7] = tointeger(interval) % 12
  end
  for _, note in ipairs(notes) do
    if not (note.pitch and root.pitch) then return false end
    local interval = note.pitch - root.pitch
    if spelled[interval.number % 7] ~= tointeger(interval) % 12 then
      return false
    end
  end
  return true
end

--- Finds the root and quality of notes that make up a chord.
-- @param notes A table of {number=, pitch=}, the lowest first
-- @param accepts Whether to accept notes, a root and a quality
-- @param allow_rare Whether a note above the lowest may be the root of a rare
-- quality
-- @return The number of a note that is the root, and the quality, or nil
local function find_root(notes, without_fifth, accepts, allow_rare)
  local best_root, best_rank
  for i, root in ipairs(notes) do
    local classes, class_count = {}, 0
    for _, note in ipairs(notes) do
      local class = (note.number - root.number) % 12
      if not classes[class] then
        classes[class] = true
        class_count = class_count + 1
      end
    end
    for rank, quality in ipairs(qualities) do
      if rank > common_quality_count and i > 1 and not allow_rare then break end
      if has_quality(classes, class_count, quality, without_fifth)
          and accepts(notes, root, quality) then
        -- The lowest note is the root if it can be.
        if i == 1 then return root.number, quality end
        if not best_rank or rank < best_rank then
          best_root, best_rank = root.number, rank
        end
        break
      end
    end
  end
  if not best_root then return nil end
  return best_root, qualities[best_rank]
end

local function accept_any() return true end

--- Names the chord that some notes form.
-- Inversions and doubled notes are recognized, and so are sevenths and larger
-- chords without their fifth. When notes form more than one chord, such as
-- C E G A (C6 and Am7), the one with the lowest note as its root is chosen, or
-- else the plainest. The spelling of Pitch objects comes first: B D F Ab is
-- Bdim7 in any inversion.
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

  -- The spelling tells the root of a chord that divides the octave evenly.
  local root_number, quality
  for _, allow_rare in ipairs{false, true} do
    for _, without_fifth in ipairs{false, true} do
      for _, accepts in ipairs{is_spelled_as, accept_any} do
        if not root_number then
          root_number, quality =
            find_root(notes, without_fifth, accepts, allow_rare)
        end
      end
    end
  end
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
    * compat.floordiv(notes[1].number - tointeger(root), 12)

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
-- are written with figures, unless the quality has a number of its own, as in
-- Vsus4. The bass of any other chord is left out.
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

----------------------------------------------------------------------
-- The chords of a scale
----------------------------------------------------------------------

--- The chord on a degree of a scale, made of every other note of it.
-- @tparam Scale scale
-- @tparam number degree From 0
-- @tparam[opt=3] number size Notes: 3 for a triad, 4 for a seventh. In a scale
-- with an even number of notes, half of them are every other note.
-- @treturn Chord Its quality has a name when there is one for the notes with
-- this root. A scale without seven notes cannot spell every chord in thirds, so
-- its chords may be spelled another way than the scale.
function diatonic_chord(scale, degree, size)
  size = size or 3
  local largest = compat.len(scale)
  if largest % 2 == 0 then largest = compat.floordiv(largest, 2) end
  if size < 1 or size > largest or size % 1 ~= 0 then
    error('diatonic_chord: a chord of this scale has from 1 to '
      .. largest .. ' notes', 2)
  end
  local pitches = List{}
  for i = 0, size - 1 do pitches[i + 1] = scale:to_pitch(degree + 2 * i) end
  local chord = Chord{pitches = pitches}
  local similar
  for _, quality in ipairs(qualities) do
    if quality == chord.quality then
      return Chord{root = chord.root, quality = quality}
    end
    if not similar and quality:sounds_like(chord.quality) then
      similar = quality
    end
  end
  if similar and compat.len(scale) ~= 7 then
    return Chord{root = chord.root, quality = similar}
  end
  return chord
end

--- The chords on every degree of a scale.
-- @tparam Scale scale
-- @tparam[opt=3] number size Notes in each chord
-- @treturn List
-- @usage
-- diatonic_chords(Scale{tonic=Pitch.c4, mode=Mode.major})[5]  -- G major
function diatonic_chords(scale, size)
  local result = List{}
  for degree = 0, compat.len(scale) - 1 do
    result[degree + 1] = diatonic_chord(scale, degree, size)
  end
  return result
end

--- The chord whose root is a tritone away, spelled simply. That of a dominant
-- seventh has the same third and seventh, so it can take its place.
-- @tparam Chord chord Usually a dominant seventh
-- @treturn Chord With the same quality
function tritone_substitute(chord)
  local flat = chord:transpose(PitchInterval.diminished_fifth)
  local sharp = chord:transpose(PitchInterval.augmented_fourth)
  return math.abs(sharp.root.accidentals) < math.abs(flat.root.accidentals)
    and sharp or flat
end

return _M
