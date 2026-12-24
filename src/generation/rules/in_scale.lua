-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Rule requiring all pitches to be in a given scale.
-- @module musica.generation.rules.in_scale

local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List

local Rule = rule_module.Rule
-- Note: Scale is received as a parameter, no need to import it

--- Rule requiring all pitches to be within a specific scale.
-- Uses modular arithmetic (pitch % 12) to check scale membership
-- across all octaves.
-- @type InScaleRule
InScaleRule = class 'InScaleRule' : extends(Rule) {
  --- Creates a new InScaleRule.
  -- @tparam InScaleRule self
  -- @tparam table args Configuration table
  -- @tparam Scale args.scale The scale to constrain pitches to
  -- @tparam[opt='in_scale'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'in_scale',
      enabled = args.enabled,
    })
    self.scale = args.scale
  end,

  --- Validates that all notes in a figure are in the scale.
  -- @tparam InScaleRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if all notes are in scale
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    for i, note in ipairs(figure.notes) do
      if not self.scale:contains(note.pitch) then
        return false, compat.format('Note %d (%s) not in scale %s',
          i, note.pitch, self.scale)
      end
    end
    return true
  end,

  --- Converts to Z3 constraints.
  -- Each pitch is outside every gap between neighboring notes of the scale. Z3
  -- finds that far easier than the remainder of a division by 12.
  -- @tparam InScaleRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr Z3 constraint expression
  to_z3 = function(self, ctx)
    -- The gaps among the notes that MIDI has, as the notes on either side.
    local gaps = List{}
    local below = -1
    for number = 0, 128 do
      if number == 128 or self.scale:contains(number) then
        if number - below > 1 then
          gaps:insert({below = ctx:int_val(below), above = ctx:int_val(number)})
        end
        below = number
      end
    end

    local constraints = List{}
    for _, pitch_var in ipairs(ctx:get_pitch_vars()) do
      for _, gap in ipairs(gaps) do
        constraints:insert(ctx:any(List{
          pitch_var:le(gap.below), pitch_var:ge(gap.above)}))
      end
    end

    return ctx:all(constraints)
  end,

  __tostring = function(self)
    return compat.format('InScaleRule{scale=%s}', self.scale)
  end,
}

return _M
