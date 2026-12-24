-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Rule requiring a melody to have the shape of a Contour.
-- @module musica.generation.rules.contour

local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class

local Rule = rule_module.Rule

--- Rule requiring a melody to match a Contour exactly.
-- As with Contour:match, only the movement counts, not the degrees it starts
-- from or arrives at. Add StartOnPitchRule, EndOnPitchRule or InScaleRule for
-- those.
-- @type ContourRule
ContourRule = class 'ContourRule' : extends(Rule) {
  --- Creates a new ContourRule.
  -- @tparam ContourRule self
  -- @tparam table args Configuration table
  -- @tparam Contour args.contour The shape
  -- @tparam[opt] ContourFrame args.frame Context for the shape, as for
  -- Contour:score
  -- @tparam[opt='contour'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'contour',
      enabled = args.enabled,
    })
    self.contour = args.contour
    self.frame = args.frame
  end,

  --- Validates that the melody has the shape.
  -- @tparam ContourRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if the shape matches
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    if not self.contour:accepts_length(#figure.notes, self.frame) then
      return false, compat.format('%s cannot have %d notes',
        self.contour, #figure.notes)
    end
    local matches, score = self.contour:match(figure.notes, self.frame)
    if not matches then
      return false, compat.format('Melody does not match %s (score %.3f)',
        self.contour, score)
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- @tparam ContourRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr|nil Z3 constraint expression
  to_z3 = function(self, ctx)
    return self.contour:constrain(ctx, ctx:get_pitch_vars(), self.frame)
  end,

  __tostring = function(self)
    return compat.format('ContourRule{%s}', self.contour)
  end,
}

return _M
