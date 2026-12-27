-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Chord progressions: chords with the times they last, and how to get from
-- one to the next.
-- @module musica.progression

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'
local chord_module = require 'musica.chord'
local figure_module = require 'musica.figure'
local harmony = require 'musica.harmony'
local note_module = require 'musica.note'
local pitch_interval = require 'musica.pitch_interval'
local pitch_module = require 'musica.pitch'
local quality_module = require 'musica.quality'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local Chord = chord_module.Chord
local chord_of_numeral = harmony.chord_of_numeral
local class = llx.class
local exact_beats = beat.exact_beats
local Figure = figure_module.Figure
local isinstance = llx.isinstance
local List = llx.List
local Note = note_module.Note
local numeral_of_chord = harmony.numeral_of_chord
local Pitch = pitch_module.Pitch
local PitchInterval = pitch_interval.PitchInterval
local Quality = quality_module.Quality
local random_source = util.random_source
local tointeger = llx.tointeger

----------------------------------------------------------------------
-- Voice leading
----------------------------------------------------------------------

-- What leaving out a note of a chord costs, in semitones of movement. A perfect
-- fifth is hardly missed.
local MISSING_NOTE = 12
local MISSING_FIFTH = 3
local MISSING_ROOT = 6
-- What two voices cost that move in fifths or octaves.
local PARALLEL = 10
-- How far a voice looks for a note at first.
local LONGEST_STEP = 7
-- How far a voice may be from where it began for nothing, and what each
-- semitone more costs. Without it, voices drift apart in a long progression.
local FREE_RANGE = 5
local DRIFT = 2

--- The pitches of a chord's notes, in every octave, near a number.
local function tones_near(chord, number, reach, low, high)
  local tones = {}
  for i, interval in ipairs(chord.quality.pitch_intervals) do
    local pitch = chord.root + interval
    local distance = (tointeger(pitch) - number + reach) % 12
    for candidate = number - reach + distance, number + reach, 12 do
      if candidate >= low and candidate <= high then
        table.insert(tones, {number = candidate, tone = i, pitch = pitch})
      end
    end
  end
  table.sort(tones, function(a, b)
    local x, y = math.abs(a.number - number), math.abs(b.number - number)
    if x ~= y then return x < y end
    return a.number < b.number
  end)
  return tones
end

--- The bass of a chord in every octave, near a number.
local function basses_near(chord, number, reach, low, high)
  -- Which note of the chord it is, or 0 for another bass, as in F/G.
  local tone = 0
  for i, interval in ipairs(chord.quality.pitch_intervals) do
    if (tointeger(chord.root + interval) - tointeger(chord.bass)) % 12 == 0 then
      tone = i
    end
  end
  local tones = {}
  for candidate = math.max(number - reach, low),
      math.min(number + reach, high) do
    if (candidate - tointeger(chord.bass)) % 12 == 0 then
      table.insert(tones,
        {number = candidate, tone = tone, pitch = chord.bass})
    end
  end
  return tones
end

--- What is missing from a chord, as a cost.
local function cost_of_missing(chord, count_of_tone)
  local cost = 0
  for i, interval in ipairs(chord.quality.pitch_intervals) do
    if not count_of_tone[i] then
      cost = cost + (interval == PitchInterval.perfect_fifth and MISSING_FIFTH
        or i == 1 and MISSING_ROOT or MISSING_NOTE)
    end
  end
  return cost
end

--- Moves the notes of one chord to those of another with little movement.
-- Each voice goes to a near note of the chord, no voices cross, and every note
-- of the chord is there when there are voices enough. Parallel fifths and
-- octaves are avoided where another way is not much further.
-- @tparam Chord from A chord as it is played
-- @tparam Chord to The chord to go to, in any octave
-- @tparam[opt] table options
-- @tparam[opt=false] boolean options.keep_bass Whether the lowest voice must
-- have the bass of `to`, as it is in a chord symbol
-- @tparam[opt] Pitch options.lowest The lowest pitch allowed
-- @tparam[opt] Pitch options.highest The highest pitch allowed
-- @tparam[opt] Chord options.home A chord with as many voices, which the voices
-- stay near (default: `from`)
-- @treturn Chord `to` with another voicing
-- @usage
-- lead_voices(Chord('C'), Chord('F'))  -- C F A
function lead_voices(from, to, options)
  options = options or {}
  local low = options.lowest and tointeger(options.lowest) or 0
  local high = options.highest and tointeger(options.highest) or 127
  local function numbers_of(chord)
    local numbers = {}
    for i, pitch in ipairs(chord:get_pitches()) do
      numbers[i] = tointeger(pitch)
    end
    table.sort(numbers)
    return numbers
  end
  local voices = numbers_of(from)
  local home = options.home and numbers_of(options.home) or voices
  if #home ~= #voices then
    error('lead_voices: the home chord must have as many voices', 2)
  end
  local tone_count = #to.quality.pitch_intervals
  local must_be_complete

  local best, best_cost
  local chosen, count_of_tone = {}, {}
  local function choose(voice, cost)
    if best_cost and cost >= best_cost then return end
    if must_be_complete then
      local missing = 0
      for i = 1, tone_count do
        if not count_of_tone[i] then missing = missing + 1 end
      end
      if missing > #voices - voice + 1 then return end
    end
    if voice > #voices then
      cost = cost + cost_of_missing(to, count_of_tone)
      if not best_cost or cost < best_cost then
        best, best_cost = {}, cost
        for i, tone in ipairs(chosen) do best[i] = tone end
      end
      return
    end
    for _, tone in ipairs(chosen.options[voice]) do
      local previous = chosen[voice - 1]
      if not previous or tone.number > previous.number then
        local movement = tone.number - voices[voice]
        local extra = math.abs(movement) + DRIFT
          * math.max(math.abs(tone.number - home[voice]) - FREE_RANGE, 0)
        for other = 1, voice - 1 do
          local before = (voices[voice] - voices[other]) % 12
          local after = (tone.number - chosen[other].number) % 12
          if movement ~= 0 and before == after
              and (before == 0 or before == 7) then
            extra = extra + PARALLEL
          end
        end
        chosen[voice] = tone
        count_of_tone[tone.tone] = (count_of_tone[tone.tone] or 0) + 1
        choose(voice + 1, cost + extra)
        count_of_tone[tone.tone] = count_of_tone[tone.tone] - 1
        if count_of_tone[tone.tone] == 0 then count_of_tone[tone.tone] = nil end
        chosen[voice] = nil
      end
    end
  end
  -- Without some notes only when they cannot all be there, and further only
  -- when no voicing is near.
  for _, complete in ipairs{true, false} do
    must_be_complete = complete
    for _, reach in ipairs{LONGEST_STEP, 12, 24, 127} do
      if not best then
        chosen.options = {}
        for i, number in ipairs(voices) do
          local near = i == 1 and options.keep_bass and basses_near
            or tones_near
          chosen.options[i] = near(to, number, reach, low, high)
        end
        choose(1, 0)
      end
    end
  end
  if not best then
    error('lead_voices: the chord does not fit between the lowest and highest'
      .. ' pitch', 2)
  end

  -- The root goes to the highest place that is not above the lowest note.
  local root = to.root + PitchInterval.octave
    * compat.floordiv(best[1].number - tointeger(to.root), 12)
  local voicing = List{}
  for i, tone in ipairs(best) do
    local octaves =
      compat.floordiv(tone.number - tointeger(tone.pitch), 12)
    voicing[i] = tone.pitch + PitchInterval.octave * octaves - root
  end
  return Chord{root = root, quality = to.quality, voicing = voicing}
end

----------------------------------------------------------------------
-- Progressions
----------------------------------------------------------------------

--- Splits "ii V7 I" or "Dm7 | G7 | C" into names.
local function read_names(names)
  if type(names) ~= 'string' then return List(names) end
  local result = List{}
  for name in names:gmatch('[^%s|,]+') do result:insert(name) end
  return result
end

--- Chords one after another, each with a duration.
-- @type Progression
Progression = class 'Progression' {
  --- Constructor.
  -- @function Progression:__init
  -- @tparam Progression self
  -- @tparam table args Either `chords`, or `numerals` and `scale`
  -- @tparam[opt] List|string args.chords Chords or their symbols, or symbols
  -- in one string: "Dm7 G7 C"
  -- @tparam[opt] List|string args.numerals Roman numerals: "ii V7 I"
  -- @tparam[opt] Scale args.scale What the numerals are in, of seven notes
  -- @tparam[opt=4] number|List args.durations Beats that each chord lasts, or
  -- a list of them, which is repeated when there are more chords
  -- @usage
  -- Progression{scale=scale, numerals='I V vi IV', durations=2}
  __init = function(self, args)
    self.chords = List{}
    self.scale = args.scale
    if args.numerals then
      if not args.scale then
        error('Progression: numerals need a scale', 2)
      end
      for i, numeral in ipairs(read_names(args.numerals)) do
        self.chords[i] = chord_of_numeral(args.scale, numeral)
      end
    elseif args.chords then
      for i, chord in ipairs(read_names(args.chords)) do
        self.chords[i] = isinstance(chord, Chord) and chord or Chord(chord)
      end
    else
      error('Progression: chords or numerals are needed', 2)
    end
    local durations = args.durations or 4
    if type(durations) == 'number' then durations = {durations} end
    if #durations == 0 then
      error('Progression: at least one duration is needed', 2)
    end
    self.durations = List{}
    for i = 1, #self.chords do
      local duration = durations[(i - 1) % #durations + 1]
      if type(duration) ~= 'number' or not (duration > 0) then
        error('Progression: a duration must be a number above 0', 2)
      end
      self.durations[i] = exact_beats(duration)
    end
  end,

  --- The same durations with other chords.
  _with_chords = function(self, chords, scale)
    return Progression{chords = chords, scale = scale,
                       durations = #chords > 0 and self.durations or nil}
  end,

  --- Length of the progression in beats.
  -- @treturn number
  duration = function(self)
    local total = 0
    for _, duration in ipairs(self.durations) do
      total = exact_beats(total + duration)
    end
    return total
  end,

  --- Iterates over the chords: `for time, chord, duration in p:changes()`.
  changes = function(self)
    local i, time = 0, 0
    return function()
      i = i + 1
      local chord = self.chords[i]
      if not chord then return nil end
      local start = time
      time = exact_beats(time + self.durations[i])
      return start, chord, self.durations[i]
    end
  end,

  --- The chord that sounds at a time.
  -- @function Progression:at
  -- @tparam Progression self
  -- @tparam number time In beats
  -- @treturn Chord|nil nil before the start and from the end on
  at = function(self, time)
    time = exact_beats(time)
    for start, chord, duration in self:changes() do
      if time >= start and time < exact_beats(start + duration) then
        return chord
      end
    end
    return nil
  end,

  --- The Roman numerals of the chords.
  -- @function Progression:numerals
  -- @tparam Progression self
  -- @tparam[opt] Scale scale (default: the one it was made with)
  -- @treturn List Strings, with "?" for a chord whose quality has no name
  numerals = function(self, scale)
    scale = scale or self.scale
    if not scale then error('Progression:numerals: a scale is needed', 2) end
    local result = List{}
    for i, chord in ipairs(self.chords) do
      result[i] = numeral_of_chord(scale, chord) or '?'
    end
    return result
  end,

  --- Moves every chord by an interval.
  -- @function Progression:transpose
  -- @tparam Progression self
  -- @tparam PitchInterval|number interval An interval or a number of semitones
  -- @treturn Progression
  transpose = function(self, interval)
    local scale = self.scale and self.scale:transpose(interval)
    if scale then
      -- Keep the chords spelled as the scale is.
      interval = scale.tonic - self.scale.tonic
    end
    local chords = List{}
    for i, chord in ipairs(self.chords) do
      chords[i] = chord:transpose(interval)
    end
    return self:_with_chords(chords, scale)
  end,

  --- Voices the chords so that each leads to the next with little movement.
  -- The lowest voice moves too, so take a bass line and chord symbols from the
  -- progression as it was before, unless `keep_bass` is set.
  -- @function Progression:lead_voices
  -- @tparam Progression self
  -- @tparam[opt] table options As for lead_voices, and:
  -- @tparam[opt] Chord options.first The first chord as it is played, which
  -- sets the number of voices and where they stay (default: the first chord as
  -- it is)
  -- @treturn Progression
  lead_voices = function(self, options)
    options = options or {}
    local chords = List{}
    for i, chord in ipairs(self.chords) do
      chords[i] = i == 1 and (options.first or chord)
        or lead_voices(chords[i - 1], chord, {
          keep_bass = options.keep_bass, lowest = options.lowest,
          highest = options.highest, home = options.home or chords[1]})
    end
    return self:_with_chords(chords, self.scale)
  end,

  --- Plays each chord for as long as it lasts.
  -- @function Progression:to_figure
  -- @tparam Progression self
  -- @tparam[opt] table args
  -- @tparam[opt] number|Dynamic args.volume
  -- @tparam[opt] function args.pattern Called with a chord and its duration;
  -- returns a Figure to play instead of the held chord, such as an arpeggio
  -- @treturn Figure
  to_figure = function(self, args)
    args = args or {}
    local notes = List{}
    for time, chord, duration in self:changes() do
      if args.pattern then
        local figure = args.pattern(chord, duration)
        for _, note in ipairs(figure.notes) do
          notes:insert(note:with{time = time + note.time})
        end
      else
        for _, pitch in ipairs(chord:get_pitches()) do
          notes:insert(Note{pitch = pitch, time = time, duration = duration,
                            volume = args.volume})
        end
      end
    end
    return Figure{duration = self:duration(), notes = notes}
  end,

  --- The basses of the chords, each for as long as its chord lasts.
  -- @function Progression:bass_line
  -- @tparam Progression self
  -- @tparam[opt=2] number octave Octave to put them in
  -- @treturn Figure
  bass_line = function(self, octave)
    local melody = List{}
    for _, chord, duration in self:changes() do
      melody:insert({duration = duration, pitch = Pitch{
        pitch_class = chord.bass.pitch_class, octave = octave or 2,
        accidentals = chord.bass.accidentals}})
    end
    return Figure{melody = melody}
  end,

  --- Joins two progressions.
  __concat = function(self, other)
    local chords, durations = List(self.chords), List(self.durations)
    for i, chord in ipairs(other.chords) do
      chords:insert(chord)
      durations:insert(other.durations[i])
    end
    return Progression{chords = chords, scale = self.scale,
                       durations = #chords > 0 and durations or nil}
  end,

  __len = function(self)
    return #self.chords
  end,

  __eq = function(self, other)
    return self.chords == other.chords and self.durations == other.durations
  end,

  __tostring = function(self)
    local names = {}
    for i, chord in ipairs(self.chords) do
      names[i] = compat.format('%s:%s', chord:symbol() or tostring(chord),
                               self.durations[i])
    end
    return 'Progression{' .. table.concat(names, ' ') .. '}'
  end,
}

--- Well-known progressions, as numerals for Progression. The minor two five one
-- and the Andalusian are for a minor scale, and the others for a major one.
common_progressions = {
  pop = 'I V vi IV',
  fifties = 'I vi IV V',
  two_five_one = 'ii7 V7 Imaj7',
  minor_two_five_one = 'ii\195\1847 V7 i',
  circle = 'I IV vii\194\176 iii vi ii V I',
  pachelbel = 'I V vi iii IV I IV V',
  andalusian = 'i VII VI V',
  rhythm_changes = 'I vi ii V',
  twelve_bar_blues = 'I7 I7 I7 I7 IV7 IV7 I7 I7 V7 IV7 I7 V7',
}

----------------------------------------------------------------------
-- Cadences and invention
----------------------------------------------------------------------

local function degree_of(scale, chord)
  local degree = (chord.root - scale.tonic).number % 7
  if (tointeger(scale:to_pitch(degree)) - tointeger(chord.root)) % 12 ~= 0 then
    return nil
  end
  return degree
end

--- Names the cadence that two chords make.
-- @tparam Scale scale A scale of seven notes
-- @tparam Chord first
-- @tparam Chord second
-- @treturn string|nil "authentic" (V to I), "plagal" (IV to I), "deceptive"
-- (V to VI), "half" (anything to V), or nil
function cadence_of(scale, first, second)
  if compat.len(scale) ~= 7 then
    error('cadence_of: a scale of seven notes is needed', 2)
  end
  local from, to = degree_of(scale, first), degree_of(scale, second)
  local is_dominant = false
  -- A minor chord on the fifth degree does not lead to the tonic.
  for _, interval in ipairs(first.quality.pitch_intervals) do
    if interval == PitchInterval.major_third then is_dominant = from == 4 end
  end
  -- The leading tone, which natural minor does not have, is a semitone below.
  local is_leading =
    (tointeger(scale.tonic) - tointeger(first.root)) % 12 == 1
  if is_dominant and to == 0 or is_leading and to == 0
      and first.quality[3] == PitchInterval.diminished_fifth then
    return 'authentic'
  end
  if from == 3 and to == 0 then return 'plagal' end
  if is_dominant and to == 5 then return 'deceptive' end
  if to == 4 and from and from ~= 4 then return 'half' end
  return nil
end

-- Which degrees each degree goes to in common practice, the likelier ones
-- listed more than once.
local NEXT_DEGREES = {
  [0] = {3, 3, 4, 4, 5, 5, 1, 2},
  [1] = {4, 4, 4, 6},
  [2] = {5, 5, 3},
  [3] = {4, 4, 0, 1},
  [4] = {0, 0, 0, 5},
  [5] = {1, 1, 3, 3, 4},
  [6] = {0, 0, 2},
}

--- Makes up a progression that starts on the tonic and ends with a cadence.
-- One of two chords is the cadence alone. The dominant of a cadence is major,
-- also in a minor scale.
-- @tparam table args
-- @tparam Scale args.scale A scale of seven notes
-- @tparam[opt=4] number args.length Number of chords, at least 2
-- @tparam[opt=1] number args.seed A whole number; the same one gives the same
-- progression on every Lua
-- @tparam[opt=3] number args.size Notes in each chord: 3 or 4
-- @tparam[opt='authentic'] string args.cadence How it ends: "authentic",
-- "plagal", "deceptive" or "half"
-- @tparam[opt=4] number|List args.durations As for Progression
-- @treturn Progression
function random_progression(args)
  local scale, length = args.scale, args.length or 4
  if compat.len(scale) ~= 7 then
    error('random_progression: a scale of seven notes is needed', 2)
  end
  if length < 2 or length % 1 ~= 0 then
    error('random_progression: the length must be a whole number from 2', 2)
  end
  local endings =
    {authentic = {4, 0}, plagal = {3, 0}, deceptive = {4, 5}, half = {nil, 4}}
  local ending = endings[args.cadence or 'authentic']
  if not ending then
    error('random_progression: unknown cadence ' .. tostring(args.cadence), 2)
  end
  local random = random_source(args.seed or 1)

  local wanted = {[length] = ending[2]}
  if length > 2 then wanted[length - 1] = ending[1] end
  wanted[1] = length == 2 and ending[1] or 0
  local degrees = {}
  local function leads_to(degree, target)
    if not target then return true end
    for _, next_degree in ipairs(NEXT_DEGREES[degree]) do
      if next_degree == target then return true end
    end
    return false
  end
  for i = 1, length do
    if wanted[i] then
      degrees[i] = wanted[i]
    else
      -- One that leads on to what is wanted next, if there is any.
      local options, fallback = {}, NEXT_DEGREES[degrees[i - 1]]
      for _, degree in ipairs(fallback) do
        if leads_to(degree, wanted[i + 1]) and degree ~= wanted[i + 1] then
          table.insert(options, degree)
        end
      end
      if #options == 0 then
        for _, degree in ipairs(fallback) do
          if degree ~= wanted[i + 1] then table.insert(options, degree) end
        end
      end
      degrees[i] = options[random(1, #options)]
    end
  end

  local chords = List{}
  for i, degree in ipairs(degrees) do
    local chord = harmony.diatonic_chord(scale, degree, args.size)
    if degree == 4 and i >= length - 1
        and chord.quality.pitch_intervals[2] ~= PitchInterval.major_third then
      chord = Chord{root = chord.root, quality =
        #chord.quality.pitch_intervals > 3 and Quality.dominant_seventh
        or Quality.major}
    end
    chords[i] = chord
  end
  return Progression{chords = chords, scale = scale,
                     durations = args.durations}
end

return _M
