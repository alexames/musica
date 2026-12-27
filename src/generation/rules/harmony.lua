-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Rules that fit a melody to chords or to another melody.
-- @module musica.generation.rules.harmony

local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local exact_beats = beat.exact_beats
local List = llx.List
local tointeger = llx.tointeger

local Rule = rule_module.Rule
local TOLERANCE = rule_module.TOLERANCE
local TOTAL_TOLERANCE = rule_module.TOTAL_TOLERANCE
local sum_tolerance = rule_module.sum_tolerance
local whole_semitones = rule_module.whole_semitones

--- The constraint that a pitch is one of the notes that a test accepts.
local function pitch_among(ctx, pitch_var, accepts)
  local options = List{}
  for number = 0, 127 do
    if accepts(number) then
      options:insert(pitch_var:eq(ctx:int_val(number)))
    end
  end
  return ctx:any(options)
end

local function implies(ctx, condition, result)
  return ctx:any(List{ctx:negate(condition), result})
end

--- The semitones from C of the notes of a chord, with its bass.
local function classes_of(chord)
  local classes = {[tointeger(chord.bass) % 12] = true}
  for _, interval in ipairs(chord.quality.pitch_intervals) do
    classes[(tointeger(chord.root) + tointeger(interval)) % 12] = true
  end
  return classes
end

--- Rule requiring notes to belong to the chord that sounds as they start.
-- @type ChordToneRule
ChordToneRule = class 'ChordToneRule' : extends(Rule) {
  --- Creates a new ChordToneRule.
  -- @tparam ChordToneRule self
  -- @tparam table args Configuration table
  -- @tparam Progression args.progression The chords, from the start of the
  -- melody. Notes that start after its end may be any.
  -- @tparam[opt] number args.every Only bind notes that start on a multiple of
  -- this many beats, so that those between can be passing tones
  -- @tparam[opt='chord_tone'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'chord_tone',
      enabled = args.enabled,
    })
    if not args.progression then
      error('ChordToneRule: a progression is needed', 2)
    end
    if args.every and not (args.every > 0) then
      error('ChordToneRule: every must be above 0', 2)
    end
    self.progression = args.progression
    self.every = args.every
  end,

  --- The stretches of time in which a note may not start off its chord.
  -- @return A list of {from=, to=, classes=}: from the one up to the other, or
  -- just the one when they are the same
  _spans = function(self)
    local spans = List{}
    for time, chord, duration in self.progression:changes() do
      local finish = exact_beats(time + duration)
      local classes = classes_of(chord)
      if self.every then
        local count = math.ceil(exact_beats(time / self.every))
        while exact_beats(count * self.every) < finish do
          local on = exact_beats(count * self.every)
          spans:insert({from = on, to = on, classes = classes})
          count = count + 1
        end
      else
        spans:insert({from = time, to = finish, classes = classes})
      end
    end
    return spans
  end,

  --- From where up to where a note starts within a span. The durations before
  -- it are rounded, so it may miss a beat by a little.
  _limits = function(self, span, index)
    local tolerance = sum_tolerance(index - 1)
    local is_beat = span.from == span.to
    return span.from - tolerance, span.to + (is_beat and 1 or -1) * tolerance
  end,

  --- Validates that notes belong to their chords.
  -- @tparam ChordToneRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if they do
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local spans = self:_spans()
    for i, note in ipairs(figure.notes) do
      for _, span in ipairs(spans) do
        local from, to = self:_limits(span, i)
        if note.time >= from and note.time < to
            and not span.classes[tointeger(note.pitch) % 12] then
          return false, compat.format('Note %d (%s) is not in its chord',
            i, note.pitch)
        end
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam ChordToneRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local precision = ctx:get_duration_precision()
    local spans = self:_spans()
    local constraints = List{}
    local start = ctx:int_val(0)
    for i, pitch_var in ipairs(ctx:get_pitch_vars()) do
      for _, span in ipairs(spans) do
        local from, to = self:_limits(span, i)
        -- The first note starts at 0 whatever the lengths are.
        if i > 1 or from <= 0 and to > 0 then
          local in_chord = pitch_among(ctx, pitch_var,
            function(number) return span.classes[number % 12] end)
          if i == 1 then
            constraints:insert(in_chord)
          else
            local is_inside = ctx:all(List{
              start:ge(ctx:int_val(math.ceil(from * precision))),
              start:lt(ctx:int_val(math.ceil(to * precision))),
            })
            constraints:insert(implies(ctx, is_inside, in_chord))
          end
        end
      end
      start = start + ctx:duration_at(i)
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('ChordToneRule{%s}', self.progression)
  end,
}

-- Unisons, thirds, fifths and sixths, with their octaves.
local CONSONANCES = {0, 3, 4, 7, 8, 9}

--- Rule that makes the melody a counterpoint to another, note against note, as
-- in the first species. Each note starts and ends with one of the other melody
-- and makes a consonance with it. When both move, a fifth is not followed by a
-- fifth, nor a unison or octave by another, in whatever directions they go.
-- Moving from another interval to one of these is allowed.
-- @type CounterpointRule
CounterpointRule = class 'CounterpointRule' : extends(Rule) {
  --- Creates a new CounterpointRule.
  -- @tparam CounterpointRule self
  -- @tparam table args Configuration table
  -- @tparam Figure args.against The other melody, without rests. The context
  -- needs as many notes as it has.
  -- @tparam[opt] table args.consonances Intervals or numbers of semitones that
  -- may sound together, in any octave (default: 0, 3, 4, 7, 8, 9)
  -- @tparam[opt] string args.position "above" or "below", to stay on one side
  -- of the other melody
  -- @tparam[opt=false] boolean args.allow_parallels Whether to allow parallel
  -- fifths and octaves
  -- @tparam[opt='counterpoint'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'counterpoint',
      enabled = args.enabled,
    })
    if not args.against then
      error('CounterpointRule: a melody to go against is needed', 2)
    end
    if args.position and args.position ~= 'above'
        and args.position ~= 'below' then
      error('CounterpointRule: the position must be "above" or "below"', 2)
    end
    self.against = args.against
    self.position = args.position
    self.allow_parallels = args.allow_parallels or false
    self.is_consonant = {}
    for _, semitones in ipairs(args.consonances or CONSONANCES) do
      self.is_consonant[
        whole_semitones(semitones, 'CounterpointRule') % 12] = true
    end
    local finish = 0
    for _, note in ipairs(self.against.notes) do
      if math.abs(note.time - finish) > TOTAL_TOLERANCE then
        error('CounterpointRule: the other melody must have one note at a time'
          .. ' and no rests', 2)
      end
      finish = note:finish()
    end
  end,

  --- Whether a pitch may go with another.
  _accepts = function(self, number, other)
    if self.position == 'above' and number < other
        or self.position == 'below' and number > other then
      return false
    end
    return self.is_consonant[math.abs(number - other) % 12] or false
  end,

  --- Validates the counterpoint.
  -- @tparam CounterpointRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if it follows the rule
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local others = self.against.notes
    if #figure.notes ~= #others then
      return false, compat.format('Melody has %d notes, but the other has %d',
        #figure.notes, #others)
    end
    local time = 0
    for i, note in ipairs(figure.notes) do
      if math.abs(note.duration - others[i].duration) > TOLERANCE then
        return false, compat.format(
          'Note %d does not last as long as the other', i)
      end
      if math.abs(note.time - time) > TOTAL_TOLERANCE then
        return false, compat.format('Note %d does not start with the other', i)
      end
      time = note.time + note.duration
      local number, other = tointeger(note.pitch), tointeger(others[i].pitch)
      if not self:_accepts(number, other) then
        return false, compat.format('Note %d (%s) does not go with %s',
          i, note.pitch, others[i].pitch)
      end
      if i > 1 and not self.allow_parallels then
        local last = tointeger(figure.notes[i - 1].pitch)
        local last_other = tointeger(others[i - 1].pitch)
        local interval = math.abs(number - other) % 12
        if other ~= last_other and number ~= last
            and (interval == 0 or interval == 7)
            and math.abs(last - last_other) % 12 == interval then
          return false, compat.format(
            'Notes %d and %d move in parallel with the other melody', i - 1, i)
        end
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam CounterpointRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local others = self.against.notes
    local pitches = ctx:get_pitch_vars()
    if #pitches ~= #others then return ctx:never() end
    local constraints = List{}
    for i, pitch in ipairs(pitches) do
      local other = tointeger(others[i].pitch)
      constraints:insert(ctx:between(ctx:duration_at(i), others[i].duration,
        others[i].duration, ctx:get_duration_precision()))
      constraints:insert(pitch_among(ctx, pitch,
        function(number) return self:_accepts(number, other) end))
      if i > 1 and not self.allow_parallels then
        local last, last_other = pitches[i - 1], tointeger(others[i - 1].pitch)
        if other ~= last_other then
          for _, interval in ipairs{0, 7} do
            constraints:insert(ctx:any(List{
              pitch:eq(last),
              pitch_among(ctx, last, function(number)
                return math.abs(number - last_other) % 12 ~= interval
              end),
              pitch_among(ctx, pitch, function(number)
                return math.abs(number - other) % 12 ~= interval
              end),
            }))
          end
        end
      end
    end
    return ctx:all(constraints)
  end,

  --- Asks for the nearest durations to those of the other melody.
  preference = function(self, ctx)
    local others = self.against.notes
    if ctx:get_num_notes() ~= #others then return nil end
    local constraints = List{}
    for i, variable in ipairs(ctx:get_duration_vars()) do
      constraints[i] = variable:eq(ctx:duration_to_z3(others[i].duration))
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('CounterpointRule{%d notes}', #self.against.notes)
  end,
}

return _M
