-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Rules for constraining note durations.
-- @module musica.generation.rules.duration

local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List

local Rule = rule_module.Rule
local TOLERANCE = rule_module.TOLERANCE
local sum_tolerance = rule_module.sum_tolerance

--- Rule constraining durations to a specific range.
-- @type DurationRangeRule
DurationRangeRule = class 'DurationRangeRule' : extends(Rule) {
  --- Creates a new DurationRangeRule.
  -- @tparam DurationRangeRule self
  -- @tparam table args Configuration table
  -- @tparam[opt] number args.min_duration Minimum allowed duration
  -- @tparam[opt] number args.max_duration Maximum allowed duration
  -- @tparam[opt='duration_range'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'duration_range',
      enabled = args.enabled,
    })
    self.min_duration = args.min_duration
    self.max_duration = args.max_duration
  end,

  --- Validates that all durations are within range.
  -- @tparam DurationRangeRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if all durations in range
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    for i, note in ipairs(figure.notes) do
      if self.min_duration
          and note.duration < self.min_duration - TOLERANCE then
        return false, compat.format('Note %d duration %.3f below minimum %.3f',
          i, note.duration, self.min_duration)
      end
      if self.max_duration
          and note.duration > self.max_duration + TOLERANCE then
        return false, compat.format('Note %d duration %.3f above maximum %.3f',
          i, note.duration, self.max_duration)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam DurationRangeRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr Z3 constraint expression
  to_z3 = function(self, ctx)
    local constraints = List{}
    for i, duration_var in ipairs(ctx:get_duration_vars()) do
      constraints:insert(ctx:between(duration_var, self.min_duration,
        self.max_duration, ctx:get_duration_precision()))
    end

    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('DurationRangeRule{min=%s, max=%s}',
      self.min_duration, self.max_duration)
  end,
}

--- Rule constraining total duration of all notes.
-- @type TotalDurationRule
TotalDurationRule = class 'TotalDurationRule' : extends(Rule) {
  --- Creates a new TotalDurationRule.
  -- @tparam TotalDurationRule self
  -- @tparam table args Configuration table
  -- @tparam[opt] number args.min_total Minimum total duration
  -- @tparam[opt] number args.max_total Maximum total duration
  -- @tparam[opt] number args.exact_total Exact total
  -- duration (overrides min/max)
  -- @tparam[opt='total_duration'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'total_duration',
      enabled = args.enabled,
    })
    self.exact_total = args.exact_total
    self.min_total = args.min_total
    self.max_total = args.max_total
  end,

  --- Validates that total duration is within bounds.
  -- @tparam TotalDurationRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if total duration in range
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local total = 0
    for i, note in ipairs(figure.notes) do
      total = total + note.duration
    end

    local tolerance = sum_tolerance(#figure.notes)
    if self.exact_total then
      if math.abs(total - self.exact_total) > tolerance then
        return false, compat.format('Total duration %.3f != exact %.3f',
          total, self.exact_total)
      end
    else
      if self.min_total and total < self.min_total - tolerance then
        return false, compat.format('Total duration %.3f below minimum %.3f',
          total, self.min_total)
      end
      if self.max_total and total > self.max_total + tolerance then
        return false, compat.format('Total duration %.3f above maximum %.3f',
          total, self.max_total)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam TotalDurationRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr Z3 constraint expression
  to_z3 = function(self, ctx)
    return ctx:between(self:_sum(ctx), self.exact_total or self.min_total,
      self.exact_total or self.max_total, ctx:get_duration_precision(),
      sum_tolerance(ctx:get_num_notes()))
  end,

  _sum = function(self, ctx)
    local sum = ctx:int_val(0)
    for _, duration_var in ipairs(ctx:get_duration_vars()) do
      sum = sum + duration_var
    end
    return sum
  end,

  --- Asks for the total itself, which rounded durations may just miss.
  preference = function(self, ctx)
    if not self.exact_total then return nil end
    local total =
      math.floor(self.exact_total * ctx:get_duration_precision() + 0.5)
    return self:_sum(ctx):eq(ctx:int_val(total))
  end,

  __tostring = function(self)
    if self.exact_total then
      return compat.format('TotalDurationRule{exact=%.3f}', self.exact_total)
    else
      return compat.format('TotalDurationRule{min=%s, max=%s}',
        self.min_total or 'nil', self.max_total or 'nil')
    end
  end,
}

--- Rule constraining a specific note to have a specific duration.
-- @type FixedDurationRule
FixedDurationRule = class 'FixedDurationRule' : extends(Rule) {
  --- Creates a new FixedDurationRule.
  -- @tparam FixedDurationRule self
  -- @tparam table args Configuration table
  -- @tparam number args.index Note index (1-based)
  -- @tparam number args.duration The required duration
  -- @tparam[opt='fixed_duration'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'fixed_duration',
      enabled = args.enabled,
    })
    self.index = args.index
    self.duration = args.duration
  end,

  --- Validates that the specified note has the required duration.
  -- @tparam FixedDurationRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if duration matches
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    if not figure.notes[self.index] then
      return false, compat.format(
        'Note index %d out of range (figure has %d notes)',
        self.index, #figure.notes)
    end
    local note = figure.notes[self.index]
    if math.abs(note.duration - self.duration) > TOLERANCE then
      return false, compat.format('Note %d duration %.3f != required %.3f',
        self.index, note.duration, self.duration)
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam FixedDurationRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr Z3 constraint expression
  to_z3 = function(self, ctx)
    local duration_var = ctx:duration_at(self.index)
    if not duration_var then
      return ctx:never()
    end
    return ctx:between(duration_var, self.duration, self.duration,
      ctx:get_duration_precision())
  end,

  --- Asks for the nearest duration, where several count as the one asked for.
  preference = function(self, ctx)
    local variable = ctx:duration_at(self.index)
    return variable and variable:eq(ctx:duration_to_z3(self.duration)) or nil
  end,

  __tostring = function(self)
    return compat.format('FixedDurationRule{index=%d, duration=%.3f}',
      self.index, self.duration)
  end,
}

return _M
