-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Rules for melodies that are good to sing: which intervals and rhythms they
-- have, what follows a leap, and where the highest note is.
-- @module musica.generation.rules.melody

local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List
local tointeger = llx.tointeger

local Rule = rule_module.Rule
local TOLERANCE = rule_module.TOLERANCE
local TOTAL_TOLERANCE = rule_module.TOTAL_TOLERANCE
local whole_semitones = rule_module.whole_semitones

--- Check a whole number from 1.
local function check_count(value, name, what)
  if type(value) ~= 'number' or value < 1 or value % 1 ~= 0 then
    error(compat.format('%s: the %s must be a whole number from 1',
      name, what), 3)
  end
  return tointeger(value)
end

local function numbers_of(figure)
  local numbers = {}
  for i, note in ipairs(figure.notes) do numbers[i] = tointeger(note.pitch) end
  return numbers
end

--- Rule forbidding some intervals between consecutive notes.
-- @type ForbiddenIntervalsRule
ForbiddenIntervalsRule = class 'ForbiddenIntervalsRule' : extends(Rule) {
  --- Creates a new ForbiddenIntervalsRule.
  -- @tparam ForbiddenIntervalsRule self
  -- @tparam[opt] table args Configuration table
  -- @tparam[opt={6,10,11}] table args.intervals Intervals or numbers of
  -- semitones, up or down (default: the tritone and the sevenths)
  -- @tparam[opt='forbidden_intervals'] string args.name Rule name
  __init = function(self, args)
    args = args or {}
    Rule.__init(self, {
      name = args.name or 'forbidden_intervals',
      enabled = args.enabled,
    })
    self.intervals = List{}
    for i, interval in ipairs(args.intervals or {6, 10, 11}) do
      self.intervals[i] =
        math.abs(whole_semitones(interval, 'ForbiddenIntervalsRule'))
    end
  end,

  --- Validates that no forbidden interval occurs.
  -- @tparam ForbiddenIntervalsRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if none does
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local numbers = numbers_of(figure)
    for i = 2, #numbers do
      local distance = math.abs(numbers[i] - numbers[i - 1])
      if self.intervals:contains(distance) then
        return false, compat.format(
          'Forbidden interval of %d semitones between notes %d and %d',
          distance, i - 1, i)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam ForbiddenIntervalsRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local pitches = ctx:get_pitch_vars()
    local constraints = List{}
    for i = 2, #pitches do
      local difference = pitches[i] - pitches[i - 1]
      for _, distance in ipairs(self.intervals) do
        constraints:insert(difference:ne(ctx:int_val(distance)))
        constraints:insert(difference:ne(ctx:int_val(-distance)))
      end
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('ForbiddenIntervalsRule{%s}', self.intervals)
  end,
}

--- Rule requiring a leap to be followed by a step the other way.
-- A leap to the last note is free.
-- @type LeapRecoveryRule
LeapRecoveryRule = class 'LeapRecoveryRule' : extends(Rule) {
  --- Creates a new LeapRecoveryRule.
  -- @tparam LeapRecoveryRule self
  -- @tparam[opt] table args Configuration table
  -- @tparam[opt=5] number args.leap Semitones from which a movement is a leap
  -- @tparam[opt=2] number args.step The most semitones that a step has
  -- @tparam[opt='leap_recovery'] string args.name Rule name
  __init = function(self, args)
    args = args or {}
    Rule.__init(self, {
      name = args.name or 'leap_recovery',
      enabled = args.enabled,
    })
    self.leap = check_count(args.leap or 5, 'LeapRecoveryRule', 'leap')
    self.step = check_count(args.step or 2, 'LeapRecoveryRule', 'step')
  end,

  --- Validates that leaps are followed by steps back.
  -- @tparam LeapRecoveryRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if they are
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local numbers = numbers_of(figure)
    for i = 3, #numbers do
      local leap = numbers[i - 1] - numbers[i - 2]
      local back = numbers[i - 1] - numbers[i]
      if leap < 0 then leap, back = -leap, -back end
      if leap >= self.leap and (back < 1 or back > self.step) then
        return false, compat.format(
          'Note %d does not step back after a leap', i)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam LeapRecoveryRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local pitches = ctx:get_pitch_vars()
    local leap, step = ctx:int_val(self.leap), ctx:int_val(self.step)
    local one = ctx:int_val(1)
    local constraints = List{}
    for i = 3, #pitches do
      for _, pair in ipairs{
          {pitches[i - 1] - pitches[i - 2], pitches[i - 1] - pitches[i]},
          {pitches[i - 2] - pitches[i - 1], pitches[i] - pitches[i - 1]}} do
        local movement, back = pair[1], pair[2]
        constraints:insert(ctx:any(List{
          movement:lt(leap), ctx:all(List{back:ge(one), back:le(step)})}))
      end
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('LeapRecoveryRule{leap=%d, step=%d}',
      self.leap, self.step)
  end,
}

--- Rule limiting how many times in a row a pitch may sound.
-- @type MaxRepeatsRule
MaxRepeatsRule = class 'MaxRepeatsRule' : extends(Rule) {
  --- Creates a new MaxRepeatsRule.
  -- @tparam MaxRepeatsRule self
  -- @tparam[opt] table args Configuration table
  -- @tparam[opt=1] number args.count 1 forbids any repeated note
  -- @tparam[opt='max_repeats'] string args.name Rule name
  __init = function(self, args)
    args = args or {}
    Rule.__init(self, {
      name = args.name or 'max_repeats',
      enabled = args.enabled,
    })
    self.count = check_count(args.count or 1, 'MaxRepeatsRule', 'count')
  end,

  --- Validates that no pitch sounds too often in a row.
  -- @tparam MaxRepeatsRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if none does
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local run, previous = 0, nil
    for i, number in ipairs(numbers_of(figure)) do
      run = number == previous and run + 1 or 1
      previous = number
      if run > self.count then
        return false, compat.format('Note %d repeats a pitch too often', i)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam MaxRepeatsRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local pitches = ctx:get_pitch_vars()
    local constraints = List{}
    for i = self.count + 1, #pitches do
      local changes = List{}
      for j = i - self.count + 1, i do
        changes:insert(pitches[j]:ne(pitches[j - 1]))
      end
      constraints:insert(ctx:any(changes))
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('MaxRepeatsRule{count=%d}', self.count)
  end,
}

--- Rule requiring the highest pitch to sound only once.
-- @type SingleClimaxRule
SingleClimaxRule = class 'SingleClimaxRule' : extends(Rule) {
  --- Creates a new SingleClimaxRule.
  -- @tparam SingleClimaxRule self
  -- @tparam[opt] table args Configuration table
  -- @tparam[opt] number args.index Which note it must be, from 1
  -- @tparam[opt='single_climax'] string args.name Rule name
  __init = function(self, args)
    args = args or {}
    Rule.__init(self, {
      name = args.name or 'single_climax',
      enabled = args.enabled,
    })
    self.index = args.index
      and check_count(args.index, 'SingleClimaxRule', 'index') or nil
  end,

  --- Validates that there is one highest note.
  -- @tparam SingleClimaxRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if there is
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local highest, position, is_single
    for i, number in ipairs(numbers_of(figure)) do
      if not highest or number > highest then
        highest, position, is_single = number, i, true
      elseif number == highest then
        is_single = false
      end
    end
    if not is_single then
      return false, 'The highest pitch does not sound exactly once'
    end
    if self.index and position ~= self.index then
      return false, compat.format('The highest note is %d, expected %d',
        position, self.index)
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam SingleClimaxRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local pitches = ctx:get_pitch_vars()
    local options = List{}
    for i, climax in ipairs(pitches) do
      if not self.index or self.index == i then
        local is_above = List{}
        for j, pitch in ipairs(pitches) do
          if j ~= i then is_above:insert(climax:gt(pitch)) end
        end
        -- A note alone is the highest.
        if #is_above == 0 then return nil end
        options:insert(ctx:all(is_above))
      end
    end
    return ctx:any(options)
  end,

  __tostring = function(self)
    return compat.format('SingleClimaxRule{index=%s}', self.index)
  end,
}

--- Rule requiring notes to have the durations of a rhythm, one after another.
-- @type RhythmRule
RhythmRule = class 'RhythmRule' : extends(Rule) {
  --- Creates a new RhythmRule.
  -- @tparam RhythmRule self
  -- @tparam table args Configuration table
  -- @tparam Rhythm args.rhythm A rhythm without rests. The context needs as
  -- many notes as it has.
  -- @tparam[opt='rhythm'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'rhythm',
      enabled = args.enabled,
    })
    if not args.rhythm then error('RhythmRule: a rhythm is needed', 2) end
    for _, duration in ipairs(args.rhythm.durations) do
      if duration <= 0 then
        error('RhythmRule: the rhythm must not have rests', 2)
      end
    end
    self.rhythm = args.rhythm
  end,

  --- Validates that the notes have the rhythm.
  -- @tparam RhythmRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if they do
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local durations = self.rhythm.durations
    if #figure.notes ~= #durations then
      return false, compat.format('Melody has %d notes, but the rhythm has %d',
        #figure.notes, #durations)
    end
    local time = 0
    for i, note in ipairs(figure.notes) do
      if math.abs(note.time - time) > TOTAL_TOLERANCE then
        return false, compat.format('Note %d does not follow the last', i)
      end
      time = note.time + note.duration
      if math.abs(note.duration - durations[i]) > TOLERANCE then
        return false, compat.format('Note %d duration %.3f != %.3f',
          i, note.duration, durations[i])
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam RhythmRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local durations = self.rhythm.durations
    local variables = ctx:get_duration_vars()
    if #variables ~= #durations then return ctx:never() end
    local constraints = List{}
    for i, variable in ipairs(variables) do
      constraints:insert(ctx:between(variable, durations[i], durations[i],
        ctx:get_duration_precision()))
    end
    return ctx:all(constraints)
  end,

  --- Asks for the nearest durations to those of the rhythm.
  preference = function(self, ctx)
    local durations = self.rhythm.durations
    if ctx:get_num_notes() ~= #durations then return nil end
    local constraints = List{}
    for i, variable in ipairs(ctx:get_duration_vars()) do
      constraints[i] = variable:eq(ctx:duration_to_z3(durations[i]))
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('RhythmRule{%s}', self.rhythm)
  end,
}

--- Rule requiring each duration to be one of a list.
-- @type AllowedDurationsRule
AllowedDurationsRule = class 'AllowedDurationsRule' : extends(Rule) {
  --- Creates a new AllowedDurationsRule.
  -- @tparam AllowedDurationsRule self
  -- @tparam table args Configuration table
  -- @tparam table args.durations Durations in beats. The precision of the
  -- context must be able to express each. For triplets, a duration_precision of
  -- 960 is exact, and finds melodies of many notes much sooner than 1000.
  -- @tparam[opt='allowed_durations'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'allowed_durations',
      enabled = args.enabled,
    })
    self.durations = List(args.durations or {})
    if #self.durations == 0 then
      error('AllowedDurationsRule: durations are needed', 2)
    end
    for _, duration in ipairs(self.durations) do
      if type(duration) ~= 'number' or not (duration > 0) then
        error('AllowedDurationsRule: durations must be above 0', 2)
      end
    end
  end,

  --- Validates that every duration is allowed.
  -- @tparam AllowedDurationsRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if they are
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    for i, note in ipairs(figure.notes) do
      local is_allowed = false
      for _, duration in ipairs(self.durations) do
        if math.abs(note.duration - duration) <= TOLERANCE then
          is_allowed = true
        end
      end
      if not is_allowed then
        return false, compat.format('Note %d duration %.3f is not allowed',
          i, note.duration)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam AllowedDurationsRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    local constraints = List{}
    for i, variable in ipairs(ctx:get_duration_vars()) do
      local options = List{}
      for j, duration in ipairs(self.durations) do
        options[j] = ctx:between(variable, duration, duration,
          ctx:get_duration_precision())
      end
      constraints[i] = ctx:any(options)
    end
    return ctx:all(constraints)
  end,

  possible_durations = function(self)
    return self.durations
  end,

  --- Asks for the nearest duration to one of the list.
  preference = function(self, ctx)
    local constraints = List{}
    for i, variable in ipairs(ctx:get_duration_vars()) do
      local options = List{}
      for j, duration in ipairs(self.durations) do
        options[j] = variable:eq(ctx:duration_to_z3(duration))
      end
      constraints[i] = ctx:any(options)
    end
    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('AllowedDurationsRule{%s}', self.durations)
  end,
}

return _M
