-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- LilyPond engraving export for musica.
-- Converts Song objects to LilyPond notation format for sheet music generation.
-- @module musica.lilypond

local accidental = require 'musica.accidental'
local articulation = require 'musica.articulation'
local channel_module = require 'musica.channel'
local llx = require 'llx'
local compat = require 'llx.compat'
local key_signature = require 'musica.key_signature'
local pitch_class = require 'musica.pitch_class'
local pitch_interval = require 'musica.pitch_interval'
local pitch_module = require 'musica.pitch'
local scale_module = require 'musica.scale'
local time_signature = require 'musica.time_signature'
local timeline_module = require 'musica.timeline'

local _ENV, _M = llx.environment.create_module_environment()

local Accidental = accidental.Accidental
local Articulation = articulation.Articulation
local Channel = channel_module.Channel
local interval_of = pitch_interval.interval_of
local Pitch = pitch_module.Pitch
local PitchClass = pitch_class.PitchClass
local PitchInterval = pitch_interval.PitchInterval
local Scale = scale_module.Scale
local TimeSignature = time_signature.TimeSignature
local common_time = time_signature.common_time
local timeline_of = timeline_module.timeline_of
local isinstance = llx.isinstance
local tointeger = llx.tointeger

-- The marks that are written after a note.
local ARTICULATION_MARKS = {
  [Articulation.staccato] = '-.',
  [Articulation.staccatissimo] = '-!',
  [Articulation.tenuto] = '--',
  [Articulation.accent] = '->',
  [Articulation.marcato] = '-^',
  [Articulation.portato] = '-_',
}

-- Notes with a mean pitch below this get the bass clef: the A below middle C.
local BASS_CLEF_BELOW = 57
local MIDDLE_C = 60

-- The dynamics that LilyPond has commands for.
local DYNAMIC_COMMANDS = {}
for name in ('ppppp pppp ppp pp p mp mf f ff fff ffff fffff fp sf sff sfp sfz '
             .. 'fz sp spp rfz n'):gmatch('%a+') do
  DYNAMIC_COMMANDS[name] = true
end

-- LilyPond's names of General MIDI drums, by note number. For those of General
-- MIDI 2 that it has no name for, the names of similar ones.
local DRUM_NAMES = {
  [27] = 'cl', [28] = 'cl', [29] = 'guis', [30] = 'guil', [31] = 'cl',
  [32] = 'wbh', [33] = 'wbh', [34] = 'rb',
  [35] = 'bda', [36] = 'bd', [37] = 'ss', [38] = 'sna', [39] = 'hc',
  [40] = 'sne', [41] = 'tomfl', [42] = 'hhc', [43] = 'tomfh', [44] = 'hhp',
  [45] = 'toml', [46] = 'hho', [47] = 'tomml', [48] = 'tommh',
  [49] = 'cymca', [50] = 'tomh', [51] = 'cymra', [52] = 'cymch',
  [53] = 'rb', [54] = 'tamb', [55] = 'cyms', [56] = 'cb', [57] = 'cymcb',
  [58] = 'vibs', [59] = 'cymrb', [60] = 'boh', [61] = 'bol', [62] = 'cghm',
  [63] = 'cgho', [64] = 'cgl', [65] = 'timh', [66] = 'timl', [67] = 'agh',
  [68] = 'agl', [69] = 'cab', [70] = 'mar', [71] = 'whs', [72] = 'whl',
  [73] = 'guis', [74] = 'guil', [75] = 'cl', [76] = 'wbh', [77] = 'wbl',
  [78] = 'cuim', [79] = 'cuio', [80] = 'trim', [81] = 'trio',
  [82] = 'mar', [83] = 'tamb', [84] = 'trio', [85] = 'cl', [86] = 'toml',
  [87] = 'tomfl',
}

-- LilyPond pitch names for each pitch class
local lilypond_pitch_names = {
  [PitchClass.A] = 'a',
  [PitchClass.B] = 'b',
  [PitchClass.C] = 'c',
  [PitchClass.D] = 'd',
  [PitchClass.E] = 'e',
  [PitchClass.F] = 'f',
  [PitchClass.G] = 'g',
}

-- LilyPond uses c' for middle C (C4), c for C3, c, for C2, etc.
-- Octave 4 = no marks (middle octave in LilyPond's relative mode)
-- For absolute mode: c' is C4, c'' is C5, c is C3, c, is C2
local LILYPOND_MIDDLE_OCTAVE = 3  -- LilyPond's unmarked octave is 3

--- Convert accidentals to LilyPond suffix.
-- @param accidentals Number of semitones sharp (+) or flat (-)
-- @return LilyPond accidental string
local function accidentals_to_lilypond(accidentals)
  if accidentals == 0 then
    return ''
  elseif accidentals > 0 then
    return string.rep('is', accidentals)  -- sharp = 'is', double sharp = 'isis'
  else
    return string.rep('es', -accidentals)  -- flat = 'es', double flat = 'eses'
  end
end

--- Convert octave to LilyPond octave marks.
-- @param octave The octave number (4 = middle C octave)
-- @return LilyPond octave marks string
local function octave_to_lilypond(octave)
  local diff = octave - LILYPOND_MIDDLE_OCTAVE
  if diff > 0 then
    return string.rep("'", diff)  -- Higher octaves use apostrophes
  elseif diff < 0 then
    return string.rep(",", -diff)  -- Lower octaves use commas
  else
    return ''
  end
end

--- Quote a string for LilyPond.
local function quote(value)
  return '"' .. tostring(value):gsub('[\\"]', '\\%0') .. '"'
end

--- Convert a pitch to LilyPond notation.
-- @param pitch A Pitch, or a MIDI note number
-- @param[opt] key A Scale; a number in it is spelled as the scale spells it
-- @return LilyPond pitch string (e.g., "c'", "fis''", "bes,")
pitch_to_lilypond = function(pitch, key)
  if not isinstance(pitch, Pitch) then
    pitch = tointeger(pitch)
    local scale_index = isinstance(key, Scale) and key:to_scale_index(pitch)
    pitch = scale_index and key:to_pitch(scale_index)
      or Pitch{midi_index=pitch}
  elseif math.abs(pitch.accidentals) > 2 then
    -- LilyPond has no triple sharps or flats.
    pitch = Pitch{midi_index=tointeger(pitch)}
  end
  local name = lilypond_pitch_names[pitch.pitch_class]
  local acc = accidentals_to_lilypond(pitch.accidentals)
  local oct = octave_to_lilypond(pitch.octave)
  return name .. acc .. oct
end

-- Rhythms are worked out in whole ticks. A beat (quarter note) has 20160, which
-- divides evenly by 64 and by 9 * 5 * 7.
local TICKS_PER_BEAT = 20160

-- Written durations are counted in 256th notes.
local UNITS_PER_BEAT = 64
local TICKS_PER_UNIT = TICKS_PER_BEAT / UNITS_PER_BEAT

-- Tuplets: this many notes in the time of `normal`.
local TUPLETS = {
  {count = 3, normal = 2},
  {count = 5, normal = 4},
  {count = 7, normal = 4},
  {count = 9, normal = 8},
}

-- The ways to divide a beat, in the order they are tried.
local BEAT_DIVISIONS =
  {1, 2, 4, 3, 8, 6, 5, 16, 12, 7, 10, 24, 9, 32, 14, 20, 15, 18, 28, 36,
   40, 48, 56, 72}
-- Those that a time near one is taken to mean. With finer ones, any time would
-- be near one.
local ROUNDED_DIVISIONS = {1, 2, 4, 3, 8, 6, 5, 16, 12, 7, 10, 24, 9, 14}
local COARSELY_ROUNDED_DIVISIONS = {1, 2, 4, 3, 8, 6, 5, 7, 10, 9, 14}
-- Those that uneven playing is moved to.
local PLAYED_DIVISIONS = {1, 2, 4, 3}

-- How far, in beats, a time may be from a division and still be on it. MIDI
-- files round times to whole MIDI ticks, of which a beat may have only 96.
local EXACT = 0.0001
local ROUNDED = 0.0015
local COARSELY_ROUNDED = 0.006
local PLAYED = 0.06

local function nearest_division(beats, division)
  return math.floor(beats * division + 0.5) / division
end

--- Whether every time is on a division of the beat.
local function all_on_division(times, division, tolerance)
  for _, time in ipairs(times) do
    if math.abs(time - nearest_division(time, division)) > tolerance then
      return false
    end
  end
  return true
end

--- Find the first division that every time is on.
local function find_division(times, divisions, tolerance)
  for _, division in ipairs(divisions) do
    if all_on_division(times, division, tolerance) then return division end
  end
  return nil
end

--- Move a time in beats to a division, in ticks.
local function snap(beats, division)
  return math.floor(beats * division + 0.5) * (TICKS_PER_BEAT / division)
end

--- Convert a single time or length in beats to ticks.
-- One on no division goes to the nearest sixty-fourth note.
local function to_ticks(beats)
  local division = find_division({beats}, BEAT_DIVISIONS, EXACT)
    or find_division({beats}, ROUNDED_DIVISIONS, ROUNDED) or 16
  return snap(beats, division)
end

--- The LilyPond name of a duration that one note value can write.
-- @param units Duration in 256th notes
-- @return A string such as "4." or nil
local function note_value(units)
  local undotted = 4 * UNITS_PER_BEAT
  while undotted >= 1 do
    local name = compat.format('%d', 4 * UNITS_PER_BEAT / undotted)
    if units == undotted then return name end
    if units == undotted * 1.5 then return name .. '.' end
    if units == undotted * 1.75 then return name .. '..' end
    undotted = undotted / 2
  end
  return nil
end

--- Split a duration into the note values that write it, longest first.
-- @param units Duration in 256th notes, a whole number
-- @return A table of strings
local function note_values(units)
  local values = {}
  while units > 0 do
    local value = note_value(units)
    local used = units
    if not value then
      used = 4 * UNITS_PER_BEAT
      while used > units do used = used / 2 end
      value = note_value(used)
    end
    table.insert(values, value)
    units = units - used
  end
  return values
end

--- Write a number of ticks as a scaled duration, such as "4*1/3".
-- For the rare duration that neither note values nor one tuplet can write.
local function scaled_duration(ticks)
  local a, b = ticks, TICKS_PER_BEAT
  while b ~= 0 do a, b = b, a % b end
  return compat.format('4*%d/%d', ticks / a, TICKS_PER_BEAT / a)
end

--- Write a number of ticks as the next shorter note value, scaled.
local function scaled_note_value(ticks)
  local length, name = 4 * TICKS_PER_BEAT, 1
  while length > ticks do length, name = length / 2, name * 2 end
  -- scaled_duration scales a quarter note; give it the ratio of the two.
  local ratio = scaled_duration(ticks / length * TICKS_PER_BEAT)
  return compat.format('%d%s', name, ratio:sub(2))
end

--- The strings that write a duration outside any tuplet.
local function plain_durations(ticks)
  if ticks % TICKS_PER_UNIT == 0 then
    return note_values(ticks / TICKS_PER_UNIT)
  end
  return {scaled_note_value(ticks)}
end

--- Find the LilyPond duration for a number of beats.
-- @param duration Duration in beats (quarter note = 1.0)
-- @return LilyPond duration string, and the remaining beats to tie to it
duration_to_lilypond = function(duration)
  local ticks = math.max(to_ticks(duration), TICKS_PER_BEAT / 16)
  local durations = plain_durations(ticks)
  if #durations == 1 then return durations[1], 0 end
  local first = 4 * TICKS_PER_BEAT
  while first > ticks do first = first / 2 end
  return durations[1], (ticks - first) / TICKS_PER_BEAT
end

--- Convert a Note to LilyPond notation, ignoring its time.
-- @param note A Note object
-- @param[opt] key A Scale that spells pitches given as numbers
-- @return LilyPond note string (e.g., "c'4", "fis''8.", "bes,2~ bes,8")
note_to_lilypond = function(note, key)
  local pitch = pitch_to_lilypond(note.pitch, key)
  local ticks = math.max(to_ticks(note.duration), TICKS_PER_BEAT / 16)
  return pitch .. table.concat(plain_durations(ticks), '~ ' .. pitch)
end

--- Convert a rest duration to LilyPond notation.
-- @param duration Duration in beats
-- @return LilyPond rest string (e.g., "r4", "r2.")
rest_to_lilypond = function(duration)
  local ticks = math.max(to_ticks(duration), TICKS_PER_BEAT / 16)
  return 'r' .. table.concat(plain_durations(ticks), ' r')
end

--- Generate LilyPond header block from Song metadata.
-- @param song A Song object
-- @return LilyPond header block string
header_to_lilypond = function(song)
  local lines = {'\\header {'}

  if song.title then
    table.insert(lines, '  title = ' .. quote(song.title))
  end
  if song.subtitle then
    table.insert(lines, '  subtitle = ' .. quote(song.subtitle))
  end
  if song.composer then
    table.insert(lines, '  composer = ' .. quote(song.composer))
  end
  if song.arranger then
    table.insert(lines, '  arranger = ' .. quote('Arr. ' .. song.arranger))
  end
  if song.opus then
    table.insert(lines, '  opus = ' .. quote(song.opus))
  end
  if song.dedication then
    table.insert(lines, '  dedication = ' .. quote(song.dedication))
  end
  if song.copyright then
    table.insert(lines, '  copyright = ' .. quote(song.copyright))
  end

  table.insert(lines, '}')
  return table.concat(lines, '\n')
end

local function signature_to_lilypond(signature)
  return compat.format('\\time %d/%d',
    signature.numerator, signature.denominator)
end

--- Convert time signature (meter) to LilyPond.
-- @param meter A Meter object or nil
-- @return LilyPond time signature string
meter_to_lilypond = function(meter)
  if not meter then
    return '\\time 4/4'
  end
  return signature_to_lilypond(meter:time_signature())
end

--- Convert tempo to LilyPond tempo marking.
-- LilyPond takes whole beats per minute only, so the tempo is rounded.
-- @param tempo A Tempo object or nil
-- @return LilyPond tempo string
tempo_to_lilypond = function(tempo)
  if not tempo then
    return ''
  end
  local bpm = math.max(math.floor(tempo.bpm + 0.5), 1)
  if tempo.marking then
    -- Use Italian tempo marking with BPM
    local marking_capitalized = tempo.marking:gsub('^%l', string.upper)
    return compat.format('\\tempo %s 4 = %d', quote(marking_capitalized), bpm)
  else
    return compat.format('\\tempo 4 = %d', bpm)
  end
end

--- Convert a key to LilyPond key signature.
-- @param key A Scale or key specification, or nil
-- @return LilyPond key signature string
key_to_lilypond = function(key)
  if not key then
    return '\\key c \\major'
  end
  -- If key is a Scale object, extract the tonic and mode
  if key.tonic and key.mode then
    -- Remove octave marks
    local tonic_str =
      pitch_to_lilypond(key.tonic):gsub("[',]", "")
    local _, mode_name = key_signature.key_signature_of(key)
    return compat.format('\\key %s \\%s', tonic_str, mode_name)
  end
  return '\\key c \\major'
end

--- Convert clef specification to LilyPond.
-- @param clef Clef string or nil
-- @return LilyPond clef command
clef_to_lilypond = function(clef)
  local valid_clefs = {
    treble = 'treble',
    bass = 'bass',
    alto = 'alto',
    tenor = 'tenor',
    soprano = 'soprano',
    ['treble_8'] = 'treble_8',
    ['bass_8'] = 'bass_8',
    ['treble^8'] = 'treble^8',
    ['bass^8'] = 'bass^8',
    mezzosoprano = 'mezzosoprano',
    baritone = 'baritone',
    percussion = 'percussion',
  }
  if clef and valid_clefs[clef] then
    -- A name with an octave needs quotes.
    local name = valid_clefs[clef]
    return '\\clef ' .. (name:find('^%a+$') and name or quote(name))
  end
  return '\\clef treble'
end

--- The division to move the notes of an uneven beat to.
local function played_division(starts)
  return find_division(starts, PLAYED_DIVISIONS, EXACT)
    or find_division(starts, PLAYED_DIVISIONS, PLAYED) or 16
end

--- Whether at least three notes after the beat are exactly on a division.
local function is_surely_divided(starts)
  if not find_division(starts, BEAT_DIVISIONS, EXACT) then return false end
  local seen, count = {}, 0
  for _, start in ipairs(starts) do
    local position = math.floor(start / EXACT + 0.5)
    if position > 1 and not seen[position] then
      seen[position] = true
      count = count + 1
    end
  end
  return count >= 3
end

--- The notes of a channel with their times in ticks.
-- Each beat is divided as the notes that start in it need. Where they end
-- follows: an end near no division, as in staccato or legato playing, moves to
-- the nearest sixteenth note or note of the tuplet.
-- @return A table of {start=ticks, finish=ticks, note=Note} in time order
local function quantize(channel)
  local events, starts_by_beat = {}, {}
  for _, figure_instance in ipairs(channel.figure_instances) do
    for _, note in figure_instance:time_adjusted_notes() do
      if note.time < 0 then
        error('LilyPond export: a note starts before the song does', 0)
      end
      local beat = math.floor(note.time + EXACT)
      starts_by_beat[beat] = starts_by_beat[beat] or {}
      table.insert(starts_by_beat[beat], note.time - beat)
      table.insert(events, {note = note, beat = beat, order = #events})
    end
  end

  -- The division of each beat that has one for all of its notes.
  local divisions = {}
  local beat_count, uneven_count = 0, 0
  for beat, starts in pairs(starts_by_beat) do
    local division = find_division(starts, BEAT_DIVISIONS, EXACT)
      or find_division(starts, ROUNDED_DIVISIONS, ROUNDED)
      or find_division(starts, COARSELY_ROUNDED_DIVISIONS, COARSELY_ROUNDED)
    if not division then
      for _, start in ipairs(starts) do
        if not find_division({start}, BEAT_DIVISIONS, EXACT) then
          division = played_division(starts)
          uneven_count = uneven_count + 1
          break
        end
      end
    end
    divisions[beat] = division
    beat_count = beat_count + 1
  end
  -- When many beats are uneven, one that seems finely divided is so by chance,
  -- unless several notes agree on it.
  local is_played = uneven_count > 1 and uneven_count * 4 >= beat_count
  if is_played then
    for beat, starts in pairs(starts_by_beat) do
      if not is_surely_divided(starts) then
        divisions[beat] = played_division(starts)
      end
    end
  end

  for _, event in ipairs(events) do
    local start = event.note.time - event.beat
    local division = divisions[event.beat]
    event.start = event.beat * TICKS_PER_BEAT
      + (division and snap(start, division) or to_ticks(start))
  end
  table.sort(events, function(a, b)
    if a.start ~= b.start then return a.start < b.start end
    return a.order < b.order
  end)

  local function find_finish(event)
    local finish = event.note:finish()
    local beat = math.floor(finish + EXACT)
    local offset = finish - beat
    local division = divisions[beat]
    if not division and starts_by_beat[beat] then
      return beat * TICKS_PER_BEAT + to_ticks(offset)
    end
    division = division or 1
    local found = (is_played
        or all_on_division({offset}, division, COARSELY_ROUNDED))
      and division
    if is_played then
      while found < 4 do found = found * 2 end
    end
    -- Parts of the division, down to a 128th note.
    local part = division * 2
    while not found and part <= 32 do
      local tolerance = part <= 16 and ROUNDED or EXACT
      if all_on_division({offset}, part, tolerance) then found = part end
      part = part * 2
    end
    -- Fifths are left out: 4/5 of a beat is more often a short beat.
    found = found or find_division({offset}, {3, 6, 12, 24}, ROUNDED)
      or find_division({offset}, {7, 9, 14, 28, 36},
                                      EXACT)
    if not found then
      found = division
      while found < 4 do found = found * 2 end
    end
    return beat * TICKS_PER_BEAT + snap(offset, found)
  end

  -- From last to first, to know the next start after each event.
  local next_start, current_start = math.huge, math.huge
  for i = #events, 1, -1 do
    local event = events[i]
    if event.start < current_start then
      next_start, current_start = current_start, event.start
    end
    event.finish = find_finish(event)
    if event.finish <= event.start then
      event.finish = math.min(next_start, event.start + TICKS_PER_BEAT / 16)
    end
  end
  return events
end

--- Gather a channel's notes into chords: notes that start and end together.
-- @param events What `quantize` returns, or part of it
-- @return A table of {start=ticks, finish=ticks, notes={...}} in time order
local function gather_chords(events)
  local chords = {}
  local by_extent = {}
  for _, event in ipairs(events) do
    local extent = compat.format('%d %d', event.start, event.finish)
    local chord = by_extent[extent]
    if not chord then
      chord = {start = event.start, finish = event.finish, notes = {}}
      by_extent[extent] = chord
      table.insert(chords, chord)
    end
    table.insert(chord.notes, event.note)
  end
  for _, chord in ipairs(chords) do
    table.sort(chord.notes, function(a, b)
      return tointeger(a.pitch) < tointeger(b.pitch)
    end)
    chord.top = tointeger(chord.notes[#chord.notes].pitch)
  end
  table.sort(chords, function(a, b)
    if a.start ~= b.start then return a.start < b.start end
    if a.top ~= b.top then return a.top > b.top end
    return a.finish > b.finish
  end)
  return chords
end

--- The keys of a song as a part reads them.
-- @return A Timeline, and a table that has, for each key in it that is spelled
-- another way than the transposition says, the interval between the two
local function keys_of(channel, song)
  local keys = timeline_of(song.key)
  if not channel.transposition then return keys, {} end
  local interval = interval_of(channel.transposition) * -1
  local result, is_respelled = timeline_module.Timeline{}, {}
  for time, key in keys:changes() do
    key = key:transpose(interval)
    -- Not in a key with more sharps or flats than there are notes.
    local sharps = key_signature.key_signature_of(key)
    if math.abs(sharps) > 7 then
      local respelling = PitchInterval{
        number = sharps > 0 and 1 or -1, semitone_interval = 0}
      key = key:transpose(respelling)
      is_respelled[key] = respelling
    end
    result:set(time, key)
  end
  return result, is_respelled
end

--- Write a drum by its name, or as a cowbell when its number has none.
local function drum_to_lilypond(note)
  return DRUM_NAMES[tointeger(note.pitch)] or 'cb'
end

--- Write the pitches of a chord, each once: "c'" or "<c' e'>".
-- @param keys Timeline of the part's keys, which spell pitches given as numbers
-- @param is_respelled The other result of `keys_of`
local function chord_pitches(chord, keys, is_respelled, channel)
  local transposition =
    channel.transposition and interval_of(channel.transposition)
  local function write(note)
    if channel.percussion then return drum_to_lilypond(note) end
    local pitch, key = note.pitch, keys:at(note.time)
    if transposition then
      if isinstance(pitch, Pitch) then
        pitch = pitch - transposition
        if key and is_respelled[key] and key:contains(pitch) then
          pitch = key:to_pitch(key:to_scale_index(pitch))
        end
      else
        pitch = tointeger(pitch) - tointeger(transposition)
      end
    end
    return pitch_to_lilypond(pitch, key)
  end
  local pitches, is_written = {}, {}
  local previous
  for _, note in ipairs(chord.notes) do
    local index = tointeger(note.pitch)
    -- Two drums may have one name.
    local text = write(note)
    if index ~= previous and not is_written[text] then
      table.insert(pitches, text)
      is_written[text] = true
    end
    previous = index
  end
  if #pitches == 1 then return pitches[1] end
  return '<' .. table.concat(pitches, ' ') .. '>'
end

--- Write the articulation of a chord, which follows its duration.
-- @return A string, and the Dynamic of the chord or nil
local function chord_marks(chord)
  local marks = ''
  local dynamic
  for _, note in ipairs(chord.notes) do
    local mark = note.articulation and ARTICULATION_MARKS[note.articulation]
    if mark and not marks:find(mark, 1, true) then marks = marks .. mark end
    dynamic = note.dynamic or dynamic  -- That of the highest note counts.
  end
  return marks, dynamic
end

--- Write a dynamic mark.
local function dynamic_to_lilypond(dynamic)
  local name = dynamic.short_name
  if DYNAMIC_COMMANDS[name] then return '\\' .. name end
  return '-#(make-dynamic-script ' .. quote(name) .. ')'
end

--- Add dynamics to the marks of the notes of a staff, where they change.
-- A mark counts for every voice until two that sound together differ. From then
-- on each voice needs its own, until those that sound have the same again.
local function mark_dynamics(voices)
  local segments = {}
  for number, voice in ipairs(voices) do
    local finish
    for _, segment in ipairs(voice) do
      if segment.text then
        segment.voice, segment.is_after_rest = number, finish ~= segment.start
        finish = segment.finish
        table.insert(segments, segment)
      end
    end
  end
  table.sort(segments, function(a, b)
    if a.start ~= b.start then return a.start < b.start end
    return a.voice < b.voice
  end)

  -- `shared` counts for all voices unless they differ. Else `own` has what each
  -- has a mark of its own for.
  local shared, last_written, last_voice
  local is_shared = true
  local own, sounding = {}, {}
  local function write(segment)
    segment.marks = segment.marks .. dynamic_to_lilypond(segment.dynamic)
    last_written, last_voice = segment.dynamic, segment.voice
  end

  local first = 1
  while segments[first] do
    local start = segments[first].start
    local group = {}
    while segments[first] and segments[first].start == start do
      sounding[segments[first].voice] = segments[first]
      if segments[first].dynamic then table.insert(group, segments[first]) end
      first = first + 1
    end
    if is_shared and #group > 0 then
      local dynamic, differs = group[1].dynamic, false
      for number = 1, #voices do
        local other = sounding[number]
        if other and other.finish > start and other.dynamic
            and other.dynamic ~= dynamic then
          differs = true
        end
      end
      if differs then
        is_shared = false
        own = {}
        if last_voice then own[last_voice] = shared end
        for _, segment in ipairs(group) do
          write(segment)
          own[segment.voice] = segment.dynamic
        end
      elseif dynamic ~= shared then
        write(group[1])
        shared = dynamic
      end
    else
      for _, segment in ipairs(group) do
        local dynamic = segment.dynamic
        if own[segment.voice] ~= dynamic
            or segment.is_after_rest and last_written ~= dynamic then
          write(segment)
          own[segment.voice] = dynamic
        end
      end
      if #group > 0 then
        is_shared, shared = true, last_written
        for number, segment in pairs(sounding) do
          if segment.finish > start and own[number] ~= last_written then
            is_shared = false
          end
        end
      end
    end
  end
end

--- Share chords out so that none in a voice overlap.
-- @return A table of voices. Each is a table of {start, finish, text}
-- segments that fills the time from 0 to `length`; `text` is nil for silence.
local function make_voices(chords, length, keys, is_respelled, channel)
  local voices = {}
  for _, chord in ipairs(chords) do
    local voice
    for _, candidate in ipairs(voices) do
      if candidate.finish <= chord.start then
        voice = candidate
        break
      end
    end
    if not voice then
      voice = {finish = 0}
      table.insert(voices, voice)
    end
    if voice.finish < chord.start then
      table.insert(voice, {start = voice.finish, finish = chord.start})
    end
    local marks, dynamic = chord_marks(chord)
    table.insert(voice, {
      start = chord.start, finish = chord.finish,
      text = chord_pitches(chord, keys, is_respelled, channel),
      marks = marks, dynamic = dynamic})
    voice.finish = chord.finish
  end
  mark_dynamics(voices)
  for _, voice in ipairs(voices) do
    if voice.finish < length then
      table.insert(voice, {start = voice.finish, finish = length})
    end
  end
  return voices
end

--- Write the part of a voice between two times.
-- @param segments The segments of the voice around those times
-- @param durations_of Function from ticks to a table of duration strings
local function write_span(output, segments, start, finish, silence,
                          durations_of)
  for _, segment in ipairs(segments) do
    local from = math.max(segment.start, start)
    local to = math.min(segment.finish, finish)
    if from < to then
      local durations = durations_of(to - from)
      for i, duration in ipairs(durations) do
        local continues = segment.text
          and (i < #durations or to < segment.finish)
        -- Marks go on the first of tied notes.
        local starts = from == segment.start and i == 1
        table.insert(output, (segment.text or silence) .. duration
          .. (starts and segment.marks or '') .. (continues and '~' or ''))
      end
    end
  end
end

--- Whether every time is a whole number of `unit` ticks after `start`.
local function all_on_grid(times, start, unit)
  for _, time in ipairs(times) do
    if (time - start) % unit ~= 0 then return false end
  end
  return true
end

--- Find the tuplet, if any, that a stretch of a measure needs.
-- @param times Every time in the measure at which the voice changes
-- @param start Start of the stretch
-- @param remaining Ticks from there to the end of the measure
-- @param offset Ticks from the start of the measure
-- @return The length of the stretch, a TUPLETS entry or nil, and whether
-- the stretch can only be written with scaled durations
local function find_tuplet(times, start, remaining, offset)
  local function inside(length)
    local found = {}
    for _, time in ipairs(times) do
      if time > start and time < start + length then
        table.insert(found, time)
      end
    end
    return found
  end

  -- A tuplet over several beats has a change on none but its own notes.
  for _, beats in ipairs{4, 2} do
    local length = beats * TICKS_PER_BEAT
    if length <= remaining and offset % length == 0 then
      local changes = inside(length)
      for _, tuplet in ipairs(TUPLETS) do
        if #changes > 0
            and all_on_grid(changes, start, length / tuplet.count) then
          return length, tuplet
        end
      end
    end
  end

  local length = TICKS_PER_BEAT
  while length > remaining do length = length / 2 end
  local changes = inside(length)
  if all_on_grid(changes, start, TICKS_PER_UNIT) then return length end
  for _, tuplet in ipairs(TUPLETS) do
    local unit = TICKS_PER_UNIT * tuplet.normal / tuplet.count
    if all_on_grid(changes, start, unit) then return length, tuplet end
  end
  return length, nil, true
end

--- Write one measure of a voice.
-- @param segments The segments of the voice that the measure touches
local function write_measure(segments, measure, silence)
  local start, length = measure.start, measure.length
  local finish = start + length
  local times = {}
  for _, segment in ipairs(segments) do
    if segment.start <= start and segment.finish >= finish
        and not segment.text and silence == 'r'
        and not measure.is_pickup then
      -- A rest for the whole measure, centred in it.
      local rest = scaled_duration(length / 4):gsub('^4', 'R1')
      return (rest:gsub('%*1/1$', ''))
    end
    if segment.start > start and segment.start < finish then
      table.insert(times, segment.start)
    end
  end

  local output = {}
  local plain_start = start
  local position = start
  local function finish_plain()
    if plain_start < position then
      write_span(output, segments, plain_start, position, silence,
                 plain_durations)
    end
  end
  while position < finish do
    local stretch, tuplet, scaled =
      find_tuplet(times, position, finish - position, position - start)
    if tuplet or scaled then
      finish_plain()
      if tuplet then
        local unit = TICKS_PER_UNIT * tuplet.normal / tuplet.count
        table.insert(output, compat.format('\\tuplet %d/%d {',
          tuplet.count, tuplet.normal))
        write_span(output, segments, position, position + stretch, silence,
          function(ticks) return note_values(ticks / unit) end)
        table.insert(output, '}')
      else
        write_span(output, segments, position, position + stretch, silence,
          plain_durations)
      end
      plain_start = position + stretch
    end
    position = position + stretch
  end
  finish_plain()
  return table.concat(output, ' ')
end

--- Write a voice, a measure at a time.
local function write_voice(voice, measures, silence)
  local written = {}
  local first = 1
  for _, measure in ipairs(measures) do
    local finish = measure.start + measure.length
    while voice[first] and voice[first].finish <= measure.start do
      first = first + 1
    end
    local segments = {}
    local i = first
    while voice[i] and voice[i].start < finish do
      table.insert(segments, voice[i])
      i = i + 1
    end
    table.insert(written, write_measure(segments, measure, silence))
  end
  return table.concat(written, ' |\n  ')
end

--- Divide a Song into measures.
-- A measure that a new meter cuts short gets a signature of its own.
-- @param finish The tick that the measures must reach
-- @return A table of {start=ticks, length=ticks, signature=TimeSignature,
-- is_pickup=boolean or nil}
local function make_measures(song, finish)
  local meters = {}
  for time, meter in timeline_of(song.meter):changes() do
    -- A measure can only be cut to a length that some signature has.
    local ticks = to_ticks(time)
    if ticks % (TICKS_PER_BEAT / 32) ~= 0 then ticks = snap(time, 4) end
    table.insert(meters, {start = ticks,
                          signature = meter:time_signature()})
  end
  local measures = {}
  local signature = common_time
  local start = 0
  if song.pickup and song.pickup ~= 0 then
    -- Raises for a length that cannot be written.
    signature = timeline_of(song.meter):at(0)
    signature = signature and signature:time_signature() or common_time
    signature:shortened(song.pickup)
    start = math.floor(song.pickup * TICKS_PER_BEAT + 0.5)
    measures[1] = {start = 0, length = start, signature = signature,
                   is_pickup = true}
  end
  local next_meter = 1
  while start < finish do
    while meters[next_meter] and meters[next_meter].start <= start do
      signature = meters[next_meter].signature
      next_meter = next_meter + 1
    end
    local measure = {start = start, signature = signature,
                     length = signature:duration() * TICKS_PER_BEAT}
    local change = meters[next_meter]
    if change and change.start < start + measure.length then
      measure.length = change.start - start
      measure.signature =
        signature:shortened(measure.length / TICKS_PER_BEAT)
    end
    table.insert(measures, measure)
    start = start + measure.length
  end
  return measures
end

--- The value in force when the music starts. A change too soon after that to
-- be written apart from it counts.
local function first_value(changes)
  local result = timeline_of(changes):at(0)
  for time, value in timeline_of(changes):changes() do
    if to_ticks(time) <= 0 then result = value end
  end
  return result
end

--- Work out what the parts of a Song have in common.
-- @return A table of {events, chords, finish, measures, music}: the notes, the
-- chords and the written music by channel, the tick at which the last note or
-- chord symbol ends, and the measures
local function make_layout(song)
  local layout = {events = {}, chords = {}, finish = 0, music = {}}
  for _, channel in ipairs(song.channels) do
    local events = quantize(channel)
    local chords = gather_chords(events)
    layout.events[channel], layout.chords[channel] = events, chords
    for _, chord in ipairs(chords) do
      layout.finish = math.max(layout.finish, chord.finish)
    end
  end
  if song.harmony then
    for time, _, duration in song.harmony:changes() do
      -- One that has no end is in the measure that it starts in.
      layout.finish = math.max(layout.finish,
        duration and to_ticks(time + duration) or to_ticks(time) + 1)
    end
  end
  layout.measures = make_measures(song, layout.finish)
  return layout
end

--- Convert a channel's music content to LilyPond notation.
-- Notes that overlap without starting and ending together go to separate
-- voices. Notes are split at bar lines and tied. Every channel of a song is
-- filled with rests to the same length.
-- @param channel A Channel object of the song
-- @param song The parent Song object (for key/meter info)
-- @param[opt] layout For use within this module
-- @return LilyPond music expression string
channel_to_lilypond = function(channel, song, layout)
  layout = layout or make_layout(song)
  if layout.music[channel] then return layout.music[channel] end
  local measures = layout.measures
  local last = measures[#measures]
  if not last then
    return ''
  end

  local length = last.start + last.length
  local keys, is_respelled = keys_of(channel, song)
  local voices = make_voices(layout.chords[channel], length, keys, is_respelled,
                             channel)
  if #voices == 0 then
    voices[1] = {{start = 0, finish = length}}
  end
  for i, voice in ipairs(voices) do
    -- Only the first voice shows its rests.
    voices[i] = write_voice(voice, measures, i == 1 and 'r' or 's')
  end
  local music = voices[1]
  if #voices > 1 then
    music = '<< { ' .. table.concat(voices, ' }\n  \\\\ { ') .. ' } >>'
  end
  layout.music[channel] = music
  return music
end

--- Write the tempos, meters and keys that a Song changes to after it starts.
-- @return Silent music with the changes at their times, or nil when there are
-- none
local function changes_to_lilypond(song, layout, channel)
  local finish = layout.finish
  local changes = {}
  local function add(ticks, text)
    if ticks > 0 and ticks < finish then
      table.insert(changes, {ticks = ticks, order = #changes, text = text})
    end
  end
  if not channel.percussion then
    for time, key in keys_of(channel, song):changes() do
      add(to_ticks(time), key_to_lilypond(key))
    end
  end
  local signature
  for _, measure in ipairs(layout.measures) do
    if signature ~= measure.signature then
      add(measure.start, signature_to_lilypond(measure.signature))
    end
    signature = measure.signature
  end
  for time, tempo in timeline_of(song.tempo):changes() do
    add(to_ticks(time), tempo_to_lilypond(tempo))
  end
  if #changes == 0 then return nil end
  table.sort(changes, function(a, b)
    if a.ticks ~= b.ticks then return a.ticks < b.ticks end
    return a.order < b.order
  end)
  local output = {}
  local position = 0
  for _, change in ipairs(changes) do
    if change.ticks > position then
      table.insert(output, 's' .. scaled_duration(change.ticks - position))
      position = change.ticks
    end
    table.insert(output, change.text)
  end
  -- Something must follow a change for it to take effect.
  table.insert(output, 's' .. scaled_duration(finish - position))
  return table.concat(output, ' ')
end

--- Convert a number to a LilyPond-safe identifier (using letters).
-- @param n A positive integer
-- @return A string like "A", "B", ..., "Z", "AA", "AB", etc.
local function number_to_id(n)
  local result = ''
  while n > 0 do
    n = n - 1
    result = string.char(65 + (n % 26)) .. result
    n = math.floor(n / 26)
  end
  return result
end

--- The name of a part, before any two are told apart.
local function part_name_of(channel, part_id)
  return tostring(channel.part_name or
         (channel.instrument and channel.instrument.name) or
         ('Part ' .. part_id))
end

--- The first characters of a UTF-8 string, without cutting one in half.
local function first_characters(text, count)
  local finish = 0
  for _ = 1, count do
    local _, last = text:find('^[^\128-\191][\128-\191]*', finish + 1)
    if not last then break end
    finish = last
  end
  return text:sub(1, finish)
end

--- The clef that suits the notes of a channel as they are written.
local function clef_of(channel, layout)
  if channel.clef then return channel.clef end
  local sum, count = 0, 0
  for _, chord in ipairs(layout.chords[channel] or {}) do
    for _, note in ipairs(chord.notes) do
      sum, count = sum + tointeger(note.pitch), count + 1
    end
  end
  local shift = channel.transposition
    and tointeger(interval_of(channel.transposition)) or 0
  if count > 0 and sum / count - shift < BASS_CLEF_BELOW then return 'bass' end
  return 'treble'
end

--- Write the chord symbols of a Song as text over its music.
-- @param[opt] channel The part that they are for, which may be transposed
local function harmony_to_lilypond(song, layout, channel)
  local transposition = channel and channel.transposition
    and interval_of(channel.transposition) * -1
  local keys, is_respelled
  if transposition then keys, is_respelled = keys_of(channel, song) end
  local last = layout.measures[#layout.measures]
  local finish = last and last.start + last.length or 0
  local output, position = {}, 0
  local function write(start, stop, text)
    if start > position then
      table.insert(output, '\\skip ' .. scaled_duration(start - position))
    end
    table.insert(output, quote(text) .. scaled_duration(stop - start))
    position = stop
  end
  local previous
  for time, chord, duration in song.harmony:changes() do
    local start = to_ticks(time)
    local stop = duration and to_ticks(time + duration) or finish
    if previous and start > previous.start then
      write(previous.start, math.min(previous.stop, start), previous.text)
    end
    previous = nil
    if start < finish then
      if transposition then
        chord = chord:transpose(transposition)
        local key = keys:at(time)
        local respelling = key and is_respelled[key]
        if respelling then chord = chord:transpose(respelling) end
      end
      previous = {start = start, stop = math.min(stop, finish),
                  text = chord:symbol() or chord.root:class_name() .. '?'}
    end
  end
  if previous and previous.stop > previous.start then
    write(previous.start, previous.stop, previous.text)
  end
  return table.concat(output, ' ')
end

--- Write the chord symbols of a Song as a line of text above the staves.
-- @return A string, or nil when there are none
local function harmony_line(song, layout, channel)
  if not song.harmony then return nil end
  local symbols = harmony_to_lilypond(song, layout, channel)
  if symbols == '' then return nil end
  return '\\new Lyrics \\with { \\override VerticalAxisGroup'
    .. '.staff-affinity = #DOWN } \\lyricmode { ' .. symbols .. ' }'
end

--- The staves of a channel: itself, or for the grand staff its high and low
-- notes as channels of their own.
local function staves_of(channel, layout)
  if channel.clef ~= 'grand' or channel.percussion then return {channel} end
  local split = tointeger(channel.split or MIDDLE_C)
  local staves = {}
  for i, clef in ipairs{'treble', 'bass'} do
    local staff = Channel(channel.instrument, {
      clef = clef, transposition = channel.transposition})
    -- Both have the rhythm that the channel was found to have.
    local events = {}
    for _, event in ipairs(layout.events[channel]) do
      if (tointeger(event.note.pitch) >= split) == (i == 1) then
        table.insert(events, event)
      end
    end
    layout.chords[staff] = gather_chords(events)
    staves[i] = staff
  end
  return staves
end

--- Write the music of one staff, as a variable.
-- @return A list of lines, and the music expression that uses them
local function staff_music(channel, song, name, layout)
  local lines = {}
  local mode = channel.percussion and '\\drummode {' or '{'
  table.insert(lines, name .. 'Music = ' .. mode)
  if not channel.percussion then
    table.insert(lines, '  ' .. clef_to_lilypond(clef_of(channel, layout)))
    if channel.transposition then
      -- What the written middle C sounds as, for LilyPond's own MIDI output.
      table.insert(lines, '  \\transposition ' .. pitch_to_lilypond(
        Pitch.c4 + interval_of(channel.transposition)))
    end
    local key = first_value(keys_of(channel, song))
    if key then
      table.insert(lines, '  ' .. key_to_lilypond(key))
    end
  end
  local first_measure = make_measures(song, 1)[1]
  table.insert(lines, '  ' .. signature_to_lilypond(first_measure.signature))
  if first_measure.is_pickup then
    table.insert(lines, '  \\partial '
      .. scaled_duration(first_measure.length))
  end
  local tempo = first_value(song.tempo)
  if tempo then
    table.insert(lines, '  ' .. tempo_to_lilypond(tempo))
  end
  table.insert(lines, '  ' .. channel_to_lilypond(channel, song, layout))
  table.insert(lines, '}')
  table.insert(lines, '')

  local music = '\\' .. name .. 'Music'
  local changes = changes_to_lilypond(song, layout, channel)
  if changes then
    table.insert(lines, name .. 'Changes = { ' .. changes .. ' }')
    table.insert(lines, '')
    music = '<< \\' .. name .. 'Changes ' .. music .. ' >>'
  end
  return lines, music
end

--- Generate a complete part for a single channel.
-- @param channel A Channel object
-- @param song The parent Song object
-- @param part_id Unique identifier for the part (used in variable names)
-- @return LilyPond part definition string
part_to_lilypond = function(channel, song, part_id, layout)
  layout = layout or make_layout(song)
  local lines = {}

  local part_name = part_name_of(channel, part_id)
  local short_name = channel.short_name
    or first_characters(part_name, 3) .. '.'

  -- Variable names have letters only, which is all that LilyPond allows.
  local name = 'part' .. number_to_id(part_id)
  local staves = staves_of(channel, layout)
  local musics = {}
  for i, staff in ipairs(staves) do
    local staff_name = name
    if #staves > 1 then staff_name = name .. (i == 1 and 'Upper' or 'Lower') end
    local staff_lines
    staff_lines, musics[i] = staff_music(staff, song, staff_name, layout)
    for _, line in ipairs(staff_lines) do table.insert(lines, line) end
  end

  -- Staff definition
  local kind = #staves > 1 and 'PianoStaff'
    or channel.percussion and 'DrumStaff' or 'Staff'
  table.insert(lines, name .. 'Staff = \\new ' .. kind .. ' \\with {')
  table.insert(lines, '  instrumentName = ' .. quote(part_name))
  table.insert(lines, '  shortInstrumentName = ' .. quote(short_name))
  if #staves > 1 then
    table.insert(lines, '} << \\new Staff { ' .. musics[1]
      .. ' } \\new Staff { ' .. musics[2] .. ' } >>')
  else
    table.insert(lines, '} { ' .. musics[1] .. ' }')
  end

  return table.concat(lines, '\n')
end

--- The layout block, with room for the longest of some names of parts.
local function layout_block(names)
  local longest = 0
  for _, name in ipairs(names) do
    local _, characters = name:gsub('[^\128-\191]', '')
    longest = math.max(longest, characters)
  end
  -- LilyPond leaves 15 mm by itself. The music needs most of the page.
  if longest <= 10 then return '  \\layout { }' end
  return compat.format('  \\layout { indent = %d\\mm }',
    math.min(2 * longest + 4, 60))
end

--- Generate a standalone part score for a single channel.
-- @param channel A Channel object
-- @param song The parent Song object
-- @param part_id Unique identifier for the part
-- @return Complete LilyPond file content for this part
standalone_part_to_lilypond = function(channel, song, part_id, layout)
  layout = layout or make_layout(song)
  local staff = '\\part' .. number_to_id(part_id) .. 'Staff'
  local chords = harmony_line(song, layout, channel)
  if chords then staff = '<< ' .. chords .. ' ' .. staff .. ' >>' end
  local lines = {
    '\\version "2.24.0"',
    '',
    header_to_lilypond(song),
    '',
    part_to_lilypond(channel, song, part_id, layout),
    '',
    '\\score {',
    '  ' .. staff,
    layout_block{part_name_of(channel, part_id)},
    '  \\midi { }',
    '}',
  }
  return table.concat(lines, '\n')
end

--- Generate a conductor's score with all parts.
-- @param song A Song object
-- @return Complete LilyPond file content for the conductor's score
conductor_score_to_lilypond = function(song, layout)
  layout = layout or make_layout(song)
  local lines = {
    '\\version "2.24.0"',
    '',
    header_to_lilypond(song),
    '',
  }

  -- Generate all part definitions
  local staff_refs = {}
  for i, channel in ipairs(song.channels) do
    table.insert(lines, part_to_lilypond(channel, song, i, layout))
    table.insert(lines, '')
    table.insert(staff_refs, '    \\part' .. number_to_id(i) .. 'Staff')
  end

  -- Create the score with all staves
  table.insert(lines, '\\score {')
  local chords = harmony_line(song, layout)
  if chords then table.insert(lines, '  << ' .. chords) end
  table.insert(lines, '  \\new StaffGroup <<')
  for _, ref in ipairs(staff_refs) do
    table.insert(lines, ref)
  end
  table.insert(lines, chords and '  >> >>' or '  >>')
  local names = {}
  for i, channel in ipairs(song.channels) do
    names[i] = part_name_of(channel, i)
  end
  table.insert(lines, layout_block(names))
  table.insert(lines, '  \\midi { }')
  table.insert(lines, '}')

  return table.concat(lines, '\n')
end

--- Convert a Song to a table of LilyPond engravings.
-- Returns a table containing the conductor's score and individual part scores.
-- @param song A Song object
-- @return Table mapping part names to LilyPond content strings. A name already
-- taken, by an earlier part or by "Conductor", gets a number: "Violin 2".
-- @usage
-- local engravings = song:tolilypond()
-- -- engravings["Conductor"] contains the full score
-- -- engravings["Flute I"] contains just the first flute part
tolilypond = function(song)
  local result = {}
  local layout = make_layout(song)

  -- Generate conductor's score
  result["Conductor"] = conductor_score_to_lilypond(song, layout)

  -- Generate individual parts
  local is_part_name = {}
  for i, channel in ipairs(song.channels) do
    is_part_name[part_name_of(channel, i)] = true
  end
  for i, channel in ipairs(song.channels) do
    local base_name = part_name_of(channel, i)
    local name = base_name
    local number = 2
    while result[name] or (name ~= base_name and is_part_name[name]) do
      name = base_name .. ' ' .. number
      number = number + 1
    end
    result[name] = standalone_part_to_lilypond(channel, song, i, layout)
  end

  return result
end

return _M
