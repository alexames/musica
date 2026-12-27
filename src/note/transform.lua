-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Variations of figures: ways to turn a melody into others.
-- Each function takes a Figure and returns a new one, and each is a method of
-- Figure too, so that they chain:
--
--    local answer = melody:invert_in_scale(scale):retrograde():stretch(2)
--
-- Those with "in_scale" count in degrees of a scale, and so stay in it. A note
-- between two degrees stays as far from the degree it is spelled on.
--
-- Pitches may be Pitch objects or MIDI note numbers; a number stays a number.
-- @module musica.transform

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'
local articulation_module = require 'musica.articulation'
local chord_module = require 'musica.chord'
local figure_module = require 'musica.figure'
local pitch_interval = require 'musica.pitch_interval'
local pitch_module = require 'musica.pitch'
local progression_module = require 'musica.progression'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local Articulation = articulation_module.Articulation
local Chord = chord_module.Chord
local exact_beats = beat.exact_beats
local Figure = figure_module.Figure
local isinstance = llx.isinstance
local List = llx.List
local Pitch = pitch_module.Pitch
local PitchInterval = pitch_interval.PitchInterval
local Progression = progression_module.Progression
local random_source = util.random_source
local tointeger = llx.tointeger

----------------------------------------------------------------------
-- Helpers
----------------------------------------------------------------------

local function check_figure(figure, name)
  if not isinstance(figure, Figure) then
    error(name .. ': a Figure is needed', 3)
  end
end

local function check_above_zero(value, name, what)
  if type(value) ~= 'number' or not (value > 0) or value == math.huge then
    error(name .. ': ' .. what .. ' must be a number above 0', 3)
  end
end

--- Check a whole number, and return it as an integer where Lua has them.
local function check_whole(value, name, what)
  if type(value) ~= 'number' or value % 1 ~= 0 then
    error(name .. ': ' .. what .. ' must be a whole number', 3)
  end
  return tointeger(value)
end

--- Check a number from 0 to 1.
local function check_part(value, name, what)
  if type(value) ~= 'number' or not (value >= 0 and value <= 1) then
    error(name .. ': ' .. what .. ' must be a number from 0 to 1', 3)
  end
end

local function check_scale(scale, name)
  if type(scale) ~= 'table' or not scale.tonic or not scale.mode then
    error(name .. ': a Scale is needed', 3)
  end
end

--- The notes in order of time, the lowest first of those at one time.
local function sorted_notes(figure)
  local notes = List{}
  for i, note in ipairs(figure.notes) do notes[i] = note end
  table.sort(notes)
  return notes
end

--- When the last note ends, or the figure if that is later.
local function end_of(figure)
  local finish = figure.duration
  for _, note in ipairs(figure.notes) do
    finish = math.max(finish, note:finish())
  end
  return finish
end

--- Groups the notes that start together.
-- @return A list of {time=, duration=, notes=}, by time
local function chords_of(figure)
  local groups = List{}
  for _, note in ipairs(sorted_notes(figure)) do
    local last = groups[#groups]
    if last and last.time == note.time then
      last.notes:insert(note)
      last.duration = math.max(last.duration, note.duration)
    else
      groups:insert({time = note.time, duration = note.duration,
                     notes = List{note}})
    end
  end
  return groups
end

--- Gives the pitches of groups to the times of others.
-- @param source_of Function from the position of a time to that of the pitches
local function rearrange_pitches(figure, source_of)
  local groups = chords_of(figure)
  local notes = List{}
  for i, place in ipairs(groups) do
    local source = groups[source_of(i, #groups)]
    for j, note in ipairs(source.notes) do
      -- What belongs to the place, not to the pitch, stays there.
      local there = place.notes[math.min(j, #place.notes)]
      notes:insert(there:with{pitch = note.pitch})
    end
  end
  return figure:_remade(figure.duration, notes)
end

--- The nearest degree of a scale at or below a note, and the semitones left.
-- In a scale of seven notes, a Pitch counts from the degree on its letter.
local function locate(scale, pitch)
  local number = tointeger(pitch)
  if isinstance(pitch, Pitch) and compat.len(scale) == 7 then
    local index = (pitch - scale.tonic).number
    return index, number - tointeger(scale:to_pitch(index))
  end
  local offset = 0
  local index = scale:to_scale_index(number)
  while not index do
    offset = offset + 1
    index = scale:to_scale_index(number - offset)
  end
  return index, offset
end

--- The pitch some semitones from a degree, of the same type as `like`.
local function pitch_at(scale, index, offset, like)
  local pitch = scale:to_pitch(index)
  local number = tointeger(pitch) + offset
  if not isinstance(like, Pitch) then return number end
  if offset == 0 then return pitch end
  if number == tointeger(like) then return like end
  -- Only the letters of a scale of seven notes tell how to spell the others.
  if compat.len(scale) ~= 7 then
    local octaves = (number - tointeger(like)) / 12
    if octaves % 1 ~= 0 then return Pitch{midi_index = number} end
    octaves = tointeger(octaves)
    return like + PitchInterval{
      number = 7 * octaves, semitone_interval = 12 * octaves}
  end
  return pitch + PitchInterval{number = 0, semitone_interval = offset}
end

--- A note as the later part of one that was split: struck only once, it has no
-- accent of its own.
local function continued(note)
  local mark = note.articulation
  if mark == Articulation.accent or mark == Articulation.marcato then
    return note:with{articulation = false}
  end
  return note
end

--- The first note in time.
local function first_note(figure)
  return sorted_notes(figure)[1]
end

----------------------------------------------------------------------
-- Pitch
----------------------------------------------------------------------

--- Replaces every pitch by what a function returns for it.
-- @tparam Figure figure
-- @tparam function transform Takes a pitch and its Note
-- @treturn Figure
function map_pitches(figure, transform)
  check_figure(figure, 'map_pitches')
  return figure:apply(function(note)
    return note:with{pitch = transform(note.pitch, note)}
  end)
end

--- A MIDI number as a Pitch, spelled as in a figure that has it, or else with a
-- flat when the figure has flats.
local function spelled_as(figure, number)
  number = tointeger(number)
  local pitch = Pitch{midi_index = number}
  local flats = 0
  for _, note in ipairs(figure.notes) do
    if isinstance(note.pitch, Pitch) then
      if tointeger(note.pitch) == number then return note.pitch end
      flats = flats - note.pitch.accidentals
    end
  end
  if flats > 0 and pitch.accidentals > 0 then
    return Pitch{midi_index = number + 1}
      + PitchInterval{number = 0, semitone_interval = -1}
  end
  return pitch
end

--- Turns a melody upside down: what rose falls by the same interval.
-- @tparam Figure figure
-- @tparam[opt] Pitch|number axis The pitch that stays (default: that of the
-- first note)
-- @treturn Figure
function invert(figure, axis)
  check_figure(figure, 'invert')
  if #figure.notes == 0 then return figure:_remade(figure.duration, {}) end
  axis = axis or first_note(figure).pitch
  local center = isinstance(axis, Pitch) and axis or spelled_as(figure, axis)
  return map_pitches(figure, function(pitch)
    if isinstance(pitch, Pitch) then
      return center - (pitch - center)
    end
    return 2 * tointeger(axis) - tointeger(pitch)
  end)
end

--- Turns a melody upside down within a scale: what rose falls by as many
-- degrees. A raised note becomes a lowered one. A MIDI number outside the scale
-- counts as raised, so inverting numbers twice may not give them back.
-- @tparam Figure figure
-- @tparam Scale scale
-- @tparam[opt] Pitch|number axis The pitch that stays (default: that of the
-- first note)
-- @treturn Figure
function invert_in_scale(figure, scale, axis)
  check_figure(figure, 'invert_in_scale')
  check_scale(scale, 'invert_in_scale')
  if #figure.notes == 0 then return figure:_remade(figure.duration, {}) end
  axis = axis or first_note(figure).pitch
  if not isinstance(axis, Pitch) and not scale:contains(axis) then
    axis = spelled_as(figure, axis)
  end
  local center, shift = locate(scale, axis)
  return map_pitches(figure, function(pitch)
    local index, offset = locate(scale, pitch)
    -- Only the degree of the axis turns around a raised axis. The others would
    -- leave the scale.
    if index == center then offset = offset - 2 * shift end
    return pitch_at(scale, 2 * center - index, -offset, pitch)
  end)
end

--- Moves a melody by degrees of a scale.
-- @tparam Figure figure
-- @tparam Scale scale
-- @tparam number degrees Up, or down when negative; 2 is a third
-- @treturn Figure
function transpose_in_scale(figure, scale, degrees)
  check_figure(figure, 'transpose_in_scale')
  check_scale(scale, 'transpose_in_scale')
  degrees = check_whole(degrees, 'transpose_in_scale', 'the degrees')
  return map_pitches(figure, function(pitch)
    local index, offset = locate(scale, pitch)
    return pitch_at(scale, index + degrees, offset, pitch)
  end)
end

--- Adds a second voice some degrees from every note, such as parallel thirds.
-- @tparam Figure figure
-- @tparam Scale scale
-- @tparam number degrees 2 for thirds above, -2 for thirds below
-- @treturn Figure
function harmonize_in_scale(figure, scale, degrees)
  return figure + transpose_in_scale(figure, scale, degrees)
end

--- Repeats a melody, each time moved by degrees of a scale.
-- @tparam Figure figure
-- @tparam Scale scale
-- @tparam number degrees How far each repetition is from the one before
-- @tparam[opt=2] number count How many times the melody is heard in all
-- @treturn Figure
function sequence_in_scale(figure, scale, degrees, count)
  count = check_whole(count or 2, 'sequence_in_scale', 'the count')
  if count < 1 then
    error('sequence_in_scale: the count must be at least 1', 2)
  end
  local figures = List{}
  for i = 0, count - 1 do
    figures:insert(transpose_in_scale(figure, scale, degrees * i))
  end
  return figure_module.concatenate(figures)
end

--- Puts each note on the same degree of another scale, such as from major to
-- minor.
-- @tparam Figure figure
-- @tparam Scale from
-- @tparam Scale to With as many notes
-- @treturn Figure
function change_scale(figure, from, to)
  check_figure(figure, 'change_scale')
  check_scale(from, 'change_scale')
  check_scale(to, 'change_scale')
  if compat.len(from) ~= compat.len(to) then
    error('change_scale: the scales must have as many notes as each other', 2)
  end
  return map_pitches(figure, function(pitch)
    local index, offset = locate(from, pitch)
    return pitch_at(to, index, offset, pitch)
  end)
end

--- The nearest MIDI note number that a test accepts, the lower of two.
local function nearest(number, accepts)
  for distance = 0, 127 do
    for _, candidate in ipairs{number - distance, number + distance} do
      if candidate >= 0 and candidate <= 127 and accepts(candidate) then
        return candidate
      end
    end
  end
  return number
end

--- Moves each note that is outside a scale to the nearest one in it.
-- @tparam Figure figure
-- @tparam Scale scale
-- @treturn Figure
function fit_to_scale(figure, scale)
  check_figure(figure, 'fit_to_scale')
  check_scale(scale, 'fit_to_scale')
  return map_pitches(figure, function(pitch)
    if scale:contains(pitch) then return pitch end
    local number = nearest(tointeger(pitch),
      function(candidate) return scale:contains(candidate) end)
    if not isinstance(pitch, Pitch) then return number end
    return scale:to_pitch(scale:to_scale_index(number))
  end)
end

--- Moves notes to the nearest note of the chord that sounds with them.
-- @tparam Figure figure
-- @tparam Chord|Progression harmony A chord for the whole figure, or a
-- progression that starts with it
-- @tparam[opt] number every Only change notes that start on a multiple of this
-- many beats, such as 1 or 2; those between can pass from chord to chord
-- @treturn Figure
function fit_to_chords(figure, harmony, every)
  check_figure(figure, 'fit_to_chords')
  local is_chord = isinstance(harmony, Chord)
  if not is_chord and not isinstance(harmony, Progression) then
    error('fit_to_chords: a Chord or a Progression is needed', 2)
  end
  if every then check_above_zero(every, 'fit_to_chords', 'the beats') end
  return map_pitches(figure, function(pitch, note)
    if every and exact_beats(note.time / every) % 1 ~= 0 then return pitch end
    local chord = harmony
    if not is_chord then chord = harmony:at(note.time) end
    if not chord then return pitch end
    local tone_of_class = {}
    for _, interval in ipairs(chord.quality.pitch_intervals) do
      local tone = chord.root + interval
      tone_of_class[tointeger(tone) % 12] = tone
    end
    local tone = tone_of_class[tointeger(chord.bass) % 12]
    if not tone then
      tone_of_class[tointeger(chord.bass) % 12] = chord.bass
    end
    local number = tointeger(pitch)
    if tone_of_class[number % 12] then return pitch end
    number = nearest(number,
      function(candidate) return tone_of_class[candidate % 12] end)
    if not isinstance(pitch, Pitch) then return number end
    tone = tone_of_class[number % 12]
    return tone + PitchInterval.octave
      * compat.floordiv(number - tointeger(tone), 12)
  end)
end

--- Moves notes by octaves until they are in a range.
-- @tparam Figure figure
-- @tparam Pitch|number lowest
-- @tparam Pitch|number highest At least 11 semitones above the lowest
-- @treturn Figure
function fit_to_range(figure, lowest, highest)
  check_figure(figure, 'fit_to_range')
  local low, high = tointeger(lowest), tointeger(highest)
  if high - low < 11 then
    error('fit_to_range: the range must have every note of an octave', 2)
  end
  return map_pitches(figure, function(pitch)
    local number = tointeger(pitch)
    local octaves = 0
    if number < low then
      octaves = compat.floordiv(low - number + 11, 12)
    elseif number > high then
      octaves = -compat.floordiv(number - high + 11, 12)
    end
    if octaves == 0 then return pitch end
    if isinstance(pitch, Pitch) then
      return pitch + PitchInterval.octave * octaves
    end
    return pitch + 12 * octaves
  end)
end

----------------------------------------------------------------------
-- Order
----------------------------------------------------------------------

--- Plays a figure backwards.
-- @tparam Figure figure
-- @treturn Figure
function retrograde(figure)
  check_figure(figure, 'retrograde')
  local length = end_of(figure)
  local notes = List{}
  for i, note in ipairs(figure.notes) do
    notes[i] = note:with{time = length - note:finish()}
  end
  table.sort(notes)
  return figure:_remade(length, notes)
end

--- Plays the pitches backwards in the same rhythm. Notes that start together
-- stay together.
-- @tparam Figure figure
-- @treturn Figure
function retrograde_pitches(figure)
  check_figure(figure, 'retrograde_pitches')
  return rearrange_pitches(figure, function(i, count) return count + 1 - i end)
end

--- Plays a figure backwards and upside down.
-- @tparam Figure figure
-- @tparam[opt] Pitch|number axis As for invert
-- @treturn Figure
function retrograde_inversion(figure, axis)
  return retrograde(invert(figure, axis))
end

--- Starts the pitches later in their own cycle, in the same rhythm.
-- @tparam Figure figure
-- @tparam number n How many pitches to move from the start to the end
-- @treturn Figure
function rotate_pitches(figure, n)
  check_figure(figure, 'rotate_pitches')
  n = check_whole(n, 'rotate_pitches', 'the number of pitches')
  return rearrange_pitches(figure,
    function(i, count) return (i - 1 + n) % count + 1 end)
end

--- Puts the pitches in a random order, in the same rhythm.
-- @tparam Figure figure
-- @tparam[opt=1] number seed The same one gives the same order on every Lua
-- @treturn Figure
function shuffle_pitches(figure, seed)
  check_figure(figure, 'shuffle_pitches')
  local random = random_source(seed or 1)
  local order
  return rearrange_pitches(figure, function(i, count)
    if not order then
      order = {}
      for position = 1, count do
        local other = random(1, position)
        order[position] = order[other]
        order[other] = position
      end
    end
    return order[i]
  end)
end

----------------------------------------------------------------------
-- Time
----------------------------------------------------------------------

--- Makes everything longer or shorter: 2 augments and 0.5 diminishes.
-- @tparam Figure figure
-- @tparam number factor
-- @treturn Figure
function stretch(figure, factor)
  check_figure(figure, 'stretch')
  check_above_zero(factor, 'stretch', 'the factor')
  local notes = List{}
  for i, note in ipairs(figure.notes) do
    notes[i] = note:with{time = note.time * factor,
                         duration = note.duration * factor}
  end
  return figure:_remade(figure.duration * factor, notes)
end

--- Plays the pitches in another rhythm. When it has more notes than the figure
-- the pitches start again, and when it has fewer the last ones are left out.
-- @tparam Figure figure
-- @tparam Rhythm rhythm
-- @treturn Figure
function with_rhythm(figure, rhythm)
  check_figure(figure, 'with_rhythm')
  if type(rhythm) ~= 'table' or not rhythm.durations then
    error('with_rhythm: a Rhythm is needed', 2)
  end
  local groups = chords_of(figure)
  local notes = List{}
  local time, position = 0, 0
  for _, duration in ipairs(rhythm.durations) do
    if duration > 0 and #groups > 0 then
      for _, note in ipairs(groups[position % #groups + 1].notes) do
        notes:insert(note:with{time = time, duration = duration})
      end
      position = position + 1
    end
    time = exact_beats(time + math.abs(duration))
  end
  return figure:_remade(time, notes)
end

--- Moves notes later, or earlier when negative. What goes past one end of the
-- figure comes in at the other, and a note across the end is split there.
-- @tparam Figure figure
-- @tparam number beats
-- @treturn Figure
function displace(figure, beats)
  check_figure(figure, 'displace')
  if type(beats) ~= 'number' or beats - beats ~= 0 then
    error('displace: the beats must be a number', 2)
  end
  if #figure.notes == 0 then return figure:_remade(figure.duration, {}) end
  check_above_zero(figure.duration, 'displace', "the figure's duration")
  local notes = List{}
  local length = figure.duration
  for _, note in ipairs(figure.notes) do
    local time = exact_beats(exact_beats(note.time + beats) % length)
    if time >= length then time = 0 end
    local over = exact_beats(time + note.duration - length)
    if over > 0 then
      notes:insert(note:with{time = time, duration = length - time})
      -- No further than to where it starts, for a note longer than the figure.
      if time > 0 then
        notes:insert(continued(note):with{
          time = 0, duration = math.min(over, time)})
      end
    else
      notes:insert(note:with{time = time})
    end
  end
  table.sort(notes)
  return figure:_remade(figure.duration, notes)
end

--- Cuts a part out of a figure. Notes are cut at its edges.
-- @tparam Figure figure
-- @tparam number start In beats
-- @tparam[opt] number finish (default: the end of the figure)
-- @treturn Figure
function slice(figure, start, finish)
  check_figure(figure, 'slice')
  finish = finish or figure.duration
  if type(start) ~= 'number' or type(finish) ~= 'number' or start < 0
      or finish < start then
    error('slice: it must start at 0 or later, and end after that', 2)
  end
  local notes = List{}
  for _, note in ipairs(figure.notes) do
    local from = math.max(note.time, start)
    local to = math.min(note:finish(), finish)
    if from < to then
      notes:insert(note:with{time = from - start, duration = to - from})
    end
  end
  return figure:_remade(finish - start, notes)
end

--- Moves the start of each note to a grid. Notes keep their durations, so they
-- may overlap then, and one just before the end of the figure moves to its end.
-- @tparam Figure figure
-- @tparam number grid In beats: 0.25 for sixteenth notes
-- @tparam[opt=1] number strength How far towards the grid, from 0 to 1
-- @treturn Figure
function quantize(figure, grid, strength)
  check_figure(figure, 'quantize')
  check_above_zero(grid, 'quantize', 'the grid')
  strength = strength or 1
  check_part(strength, 'quantize', 'the strength')
  return figure:apply(function(note)
    local target = exact_beats(math.floor(note.time / grid + 0.5) * grid)
    return note:with{time = note.time + (target - note.time) * strength}
  end)
end

--- Makes the first of each two short notes longer, and the second shorter.
-- All times between move with them, and so does the end of the figure if it is
-- between two such notes. Triplets are uneven after it.
-- @tparam Figure figure
-- @tparam[opt] number amount The part of the two that the first takes, from 0.5
-- (even) to below 1 (default: 2/3, that is triplets)
-- @tparam[opt=0.5] number unit The length of the even notes, in beats
-- @treturn Figure
function swing(figure, amount, unit)
  check_figure(figure, 'swing')
  amount, unit = amount or 2 / 3, unit or 0.5
  check_above_zero(unit, 'swing', 'the unit')
  if type(amount) ~= 'number' or not (amount >= 0.5 and amount < 1) then
    error('swing: the amount must be from 0.5 to below 1', 2)
  end
  local function move(time)
    local pair = math.floor(time / (2 * unit)) * 2 * unit
    local part = (time - pair) / (2 * unit)
    if part <= 0.5 then
      part = part * 2 * amount
    else
      part = amount + (part - 0.5) * 2 * (1 - amount)
    end
    return exact_beats(pair + part * 2 * unit)
  end
  local notes = List{}
  for i, note in ipairs(figure.notes) do
    local start = move(note.time)
    notes[i] = note:with{time = start, duration = move(note:finish()) - start}
  end
  return figure:_remade(move(figure.duration), notes)
end

--- Makes playing less even, as people are.
-- @tparam Figure figure
-- @tparam[opt] table options
-- @tparam[opt=1] number options.seed The same one gives the same result
-- @tparam[opt=0.02] number options.time How far a note may move, in beats
-- @tparam[opt=0.05] number options.volume How much louder or softer it may be
-- @treturn Figure
function humanize(figure, options)
  check_figure(figure, 'humanize')
  options = options or {}
  local random = random_source(options.seed or 1)
  local time, volume = options.time or 0.02, options.volume or 0.05
  local function vary_by(amount) return amount * random(-1000, 1000) / 1000 end
  return figure:apply(function(note)
    -- Sheet music keeps the dynamic that was asked for.
    return note:with{
      time = math.max(note.time + vary_by(time), 0),
      volume = math.min(math.max(note.volume + vary_by(volume), 0), 1),
      dynamic = note.dynamic,
    }
  end)
end

--- Makes each note last until the next one starts, and the last until the end
-- of the figure.
-- @tparam Figure figure
-- @treturn Figure
function fill_gaps(figure)
  check_figure(figure, 'fill_gaps')
  local groups = chords_of(figure)
  local notes = List{}
  for i, group in ipairs(groups) do
    local next_time = groups[i + 1] and groups[i + 1].time or end_of(figure)
    for _, note in ipairs(group.notes) do
      notes:insert(note:with_finish(next_time))
    end
  end
  return figure:_remade(figure.duration, notes)
end

--- Changes the volume evenly from the first note of a figure to the last.
-- @tparam Figure figure
-- @tparam number|Dynamic from From 0 to 1
-- @tparam number|Dynamic to Louder for a crescendo, softer for a diminuendo
-- @treturn Figure
function fade(figure, from, to)
  check_figure(figure, 'fade')
  local function volume_of(value)
    return type(value) == 'table' and value.volume or value
  end
  from, to = volume_of(from), volume_of(to)
  check_part(from, 'fade', 'the first volume')
  check_part(to, 'fade', 'the last volume')
  local groups = chords_of(figure)
  local first = groups[1] and groups[1].time
  local length = first and groups[#groups].time - first
  return figure:apply(function(note)
    local part = length > 0 and (note.time - first) / length or 0
    return note:with{volume = from + (to - from) * part}
  end)
end

----------------------------------------------------------------------
-- Ornament and variation
----------------------------------------------------------------------

--- Calls a function with each note of a melody and the one after it.
-- Raises when notes start together, since there is no one melody then.
local function rewrite_melody(figure, name, rewrite)
  check_figure(figure, name)
  local groups = chords_of(figure)
  local notes = List{}
  for i, group in ipairs(groups) do
    if #group.notes > 1 then
      error(name .. ': a melody with one note at a time is needed', 3)
    end
    local following = groups[i + 1] and groups[i + 1].notes[1]
    for _, note in ipairs(rewrite(group.notes[1], following, i)) do
      notes:insert(note)
    end
  end
  return figure:_remade(figure.duration, notes)
end

--- Splits a note into equal parts with the given pitches.
local function split_note(note, pitches)
  local length = note.duration / #pitches
  local notes = List{}
  for i, pitch in ipairs(pitches) do
    -- From the note's start, so that rounding does not add up.
    local start = exact_beats(note.time + (i - 1) * length)
    notes[i] = (i > 1 and continued(note) or note):with{
      pitch = pitch, time = start,
      duration = exact_beats(note.time + i * length) - start}
  end
  return notes
end

--- Fills the leaps of a melody with the notes of the scale between them, played
-- in the second half of the note before each leap. A leap over a rest stays.
-- @tparam Figure figure A melody
-- @tparam Scale scale
-- @tparam[opt=2] number largest The largest leap to fill, in degrees; 2 fills
-- thirds only
-- @treturn Figure
function add_passing_tones(figure, scale, largest)
  check_scale(scale, 'add_passing_tones')
  largest = largest or 2
  return rewrite_melody(figure, 'add_passing_tones', function(note, following)
    if not following or note:finish() < following.time then
      return {note}
    end
    local from, to =
      locate(scale, note.pitch), locate(scale, following.pitch)
    local distance = math.abs(to - from)
    if distance < 2 or distance > largest then return {note} end
    local step = to > from and 1 or -1
    local half = exact_beats(note.duration / 2)
    local passing = List{}
    for i = 1, distance - 1 do
      passing[i] = pitch_at(scale, from + i * step, 0, note.pitch)
    end
    local result = split_note(
      continued(note):with{
        time = note.time + half, duration = note.duration - half},
      passing)
    table.insert(result, 1, note:with{duration = half})
    return result
  end)
end

--- Splits long notes into the note, its neighbor in the scale, and the note
-- again.
-- @tparam Figure figure A melody
-- @tparam Scale scale
-- @tparam[opt] table options
-- @tparam[opt=1] number options.degrees 1 for the note above, -1 for below
-- @tparam[opt=1] number options.shortest Leave notes shorter than this alone
-- @treturn Figure
function add_neighbor_tones(figure, scale, options)
  check_scale(scale, 'add_neighbor_tones')
  options = options or {}
  local degrees = check_whole(
    options.degrees or 1, 'add_neighbor_tones', 'the degrees')
  local shortest = options.shortest or 1
  return rewrite_melody(figure, 'add_neighbor_tones', function(note)
    if note.duration < shortest then return {note} end
    local index = locate(scale, note.pitch)
    local quarter = exact_beats(note.duration / 4)
    local start, finish = note.time, note:finish()
    return {
      note:with{duration = 2 * quarter},
      continued(note):with{
        pitch = pitch_at(scale, index + degrees, 0, note.pitch),
        time = start + 2 * quarter, duration = quarter},
      continued(note):with{time = start + 3 * quarter,
                           duration = finish - (start + 3 * quarter)},
    }
  end)
end

--- Plays notes as trills with the note above in the scale.
-- @tparam Figure figure A melody
-- @tparam Scale scale
-- @tparam[opt] table options
-- @tparam[opt=0.125] number options.unit Length of the notes of the trill
-- @tparam[opt=1] number options.shortest Leave notes shorter than this alone
-- @treturn Figure
function trill(figure, scale, options)
  check_scale(scale, 'trill')
  options = options or {}
  local unit, shortest = options.unit or 0.125, options.shortest or 1
  check_above_zero(unit, 'trill', 'the unit')
  return rewrite_melody(figure, 'trill', function(note)
    local count = math.floor(note.duration / unit + 0.5)
    if note.duration < shortest or count < 2 then return {note} end
    local upper =
      pitch_at(scale, locate(scale, note.pitch) + 1, 0, note.pitch)
    local pitches = {}
    for i = 1, count do pitches[i] = i % 2 == 1 and note.pitch or upper end
    return split_note(note, pitches)
  end)
end

--- Reduces a melody to the notes that start on the beat, each held until the
-- next.
-- @tparam Figure figure
-- @tparam[opt=1] number every Beats between the notes to keep
-- @treturn Figure
function simplify(figure, every)
  check_figure(figure, 'simplify')
  every = every or 1
  check_above_zero(every, 'simplify', 'the beats')
  local notes = List{}
  for _, note in ipairs(figure.notes) do
    if exact_beats(note.time / every) % 1 == 0 then notes:insert(note) end
  end
  return fill_gaps(figure:_remade(figure.duration, notes))
end

local function step_note(note, scale, random)
  local degrees = random(0, 1) == 0 and -1 or 1
  local index = locate(scale, note.pitch)
  return {note:with{pitch = pitch_at(scale, index + degrees, 0, note.pitch)}}
end

--- The small changes that `vary` chooses from.
local CHANGES = {
  -- To the note above or below.
  step = step_note,
  -- The same note twice.
  repeat_note = function(note)
    return split_note(note, {note.pitch, note.pitch})
  end,
  -- A neighbor in the second half.
  neighbor = function(note, scale, random)
    local moved = step_note(note, scale, random)[1]
    return split_note(note, {note.pitch, moved.pitch})
  end,
  rest = function() return {} end,
}

--- Makes a variation of a melody with random small changes, which stay in the
-- scale. The first and last note stay, so that it still fits where it was.
-- @tparam Figure figure A melody
-- @tparam Scale scale
-- @tparam[opt] table options
-- @tparam[opt=1] number options.seed The same one gives the same variation on
-- every Lua
-- @tparam[opt=0.3] number options.amount The chance of a note to change, from
-- 0 to 1
-- @tparam[opt=0.25] number options.shortest No note is split into shorter ones
-- than this
-- @tparam[opt] table options.changes Which changes to choose from: "step",
-- "repeat_note", "neighbor" and "rest" (default: all but "rest")
-- @treturn Figure
function vary(figure, scale, options)
  check_scale(scale, 'vary')
  options = options or {}
  local random = random_source(options.seed or 1)
  local amount, shortest = options.amount or 0.3, options.shortest or 0.25
  check_part(amount, 'vary', 'the amount')
  local names = options.changes or {'step', 'neighbor', 'repeat_note'}
  for _, name in ipairs(names) do
    if not CHANGES[name] then
      error('vary: unknown change ' .. tostring(name), 2)
    end
  end
  return rewrite_melody(figure, 'vary', function(note, following, i)
    -- Drawn for every note, so that one choice does not shift the others.
    local chance, choice = random(0, 999), random(0, 999)
    if i == 1 or not following or #names == 0 or chance >= amount * 1000 then
      return {note}
    end
    local name = names[choice % #names + 1]
    if (name == 'neighbor' or name == 'repeat_note')
        and note.duration / 2 < shortest then
      return {note}
    end
    return CHANGES[name](note, scale, random)
  end)
end

-- As methods of Figure, except for those that it has.
for _, name in ipairs{
    'map_pitches', 'invert', 'invert_in_scale', 'transpose_in_scale',
    'harmonize_in_scale', 'sequence_in_scale', 'change_scale', 'fit_to_scale',
    'fit_to_chords', 'fit_to_range', 'retrograde', 'retrograde_pitches',
    'retrograde_inversion', 'rotate_pitches', 'shuffle_pitches', 'stretch',
    'with_rhythm', 'displace', 'slice', 'quantize', 'swing', 'humanize',
    'fill_gaps', 'fade', 'add_passing_tones', 'add_neighbor_tones', 'trill',
    'simplify', 'vary'} do
  Figure[name] = _M[name]
end

return _M
