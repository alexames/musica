-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Base class for musical generation rules.
-- Rules define constraints on musical sequences. They can validate existing
-- Figures and generate Z3 constraints for the Generator to solve.
-- @module musica.generation.rule

local llx = require 'llx'
local compat = require 'llx.compat'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local tointeger = llx.tointeger

--- How far a duration or volume may be from what a rule asks for. Z3 works in
-- whole units, a thousandth by default, so it cannot meet 1/3 exactly. This is
-- half a unit, and a little for rounding.
TOLERANCE = 0.0005001

--- How far a sum of durations may be from what a rule asks for: three notes of
-- 0.333 make up a beat.
TOTAL_TOLERANCE = 0.0010001

--- How far the sum of so many durations may be from what a rule asks for. Each
-- may be half a unit away, so six notes of 0.333 make up two beats.
-- @tparam number count
-- @treturn number At least TOTAL_TOLERANCE, and less than half of the shortest
-- written note
function sum_tolerance(count)
  return math.min(math.max(TOTAL_TOLERANCE, count * TOLERANCE), 0.0300001)
end

--- The semitones of an interval, or of a whole number of them.
-- @param interval A PitchInterval or a number
-- @tparam string name The rule that raises when it is neither
-- @treturn number
function whole_semitones(interval, name)
  if type(interval) == 'number' and interval % 1 ~= 0 then
    error(name .. ': semitones must be whole numbers', 3)
  end
  return tointeger(interval)
end

--- Abstract base class for musical rules.
-- Rules have two primary functions:
-- 1. Validate a Figure to check if it satisfies the rule
-- 2. Convert to Z3 constraints for use in generation
-- The two must agree: a figure passes validate exactly when it satisfies the
-- constraint.
-- @type Rule
Rule = class 'Rule' {
  --- Creates a new Rule.
  -- @tparam Rule self
  -- @tparam table args Configuration table
  -- @tparam[opt='unnamed_rule'] string args.name Name for this rule
  -- @tparam[opt=true] boolean args.enabled Whether rule is active
  __init = function(self, args)
    args = args or {}
    self.name = args.name or 'unnamed_rule'
    self.enabled = args.enabled ~= false
  end,

  --- Validates a Figure against this rule.
  -- Must be overridden in subclasses.
  -- @tparam Rule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if the figure satisfies the rule
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    error('Rule:validate must be overridden in subclass')
  end,

  --- Converts this rule to Z3 constraints.
  -- Must be overridden in subclasses.
  -- @tparam Rule self
  -- @tparam GenerationContext ctx The generation context with Z3 variables
  -- @treturn expr|nil Z3 constraint expression, or nil if every melody passes.
  -- Return ctx:never() if none can.
  to_z3 = function(self, ctx)
    error('Rule:to_z3 must be overridden in subclass')
  end,

  --- Constraints that a Generator tries to meet as well.
  -- For a rule that allows some leeway, these ask for the exact value.
  -- @tparam Rule self
  -- @tparam GenerationContext ctx
  -- @treturn expr|nil
  preference = function(self, ctx)
    return nil
  end,

  --- The only durations that a rule lets any note have, if there are few.
  -- A Generator then chooses among these, which is much easier for Z3.
  -- @tparam Rule self
  -- @treturn table|nil Durations in beats
  possible_durations = function(self)
    return nil
  end,

  __tostring = function(self)
    return compat.format('Rule<%s>', self.name)
  end,
}

return _M
