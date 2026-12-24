-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Rule for overshoot melodic patterns.
-- An overshoot pattern rises above a target pitch before descending to it,
-- creating an arc-like melodic contour.
-- @module musica.generation.rules.overshoot

local llx = require 'llx'
local compat = require 'llx.compat'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List
local tointeger = llx.tointeger

local Rule = rule_module.Rule

--- Rule implementing overshoot pattern: ascend past target, then descend to it.
-- The melody rises above the target pitch, then falls back down.
-- @type OvershootRule
OvershootRule = class 'OvershootRule' : extends(Rule) {
  --- Creates a new OvershootRule.
  -- @tparam OvershootRule self
  -- @tparam table args Configuration table
  -- @tparam Pitch args.source_pitch Starting pitch
  -- @tparam Pitch args.target_pitch Ending pitch (destination)
  -- @tparam[opt=2] number args.overshoot_amount Minimum semitones above target
  -- @tparam[opt] number args.peak_position Fixed position
  -- for the peak (1-based index)
  -- @tparam[opt='overshoot'] string args.name Rule name
  __init = function(self, args)
    Rule.__init(self, {
      name = args.name or 'overshoot',
      enabled = args.enabled,
    })
    self.source_pitch = args.source_pitch
    self.target_pitch = args.target_pitch
    self.overshoot_amount = args.overshoot_amount or 2
    self.peak_position = args.peak_position
  end,

  --- Validates that the figure follows an overshoot pattern.
  -- @tparam OvershootRule self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if pattern is valid
  -- @treturn string|nil error message if validation fails
  validate = function(self, figure)
    local notes = figure.notes
    if #notes < 3 then
      return false, 'Need at least 3 notes for overshoot pattern'
    end

    local source = tointeger(self.source_pitch)
    local target = tointeger(self.target_pitch)
    local min_peak = target + self.overshoot_amount

    -- Check first note
    if tointeger(notes[1].pitch) ~= source then
      return false, compat.format('First note is %s, expected %s',
        notes[1].pitch, self.source_pitch)
    end

    -- Check last note
    if tointeger(notes[#notes].pitch) ~= target then
      return false, compat.format('Last note is %s, expected %s',
        notes[#notes].pitch, self.target_pitch)
    end

    local peak_val = -math.huge
    for _, note in ipairs(notes) do
      peak_val = math.max(peak_val, tointeger(note.pitch))
    end

    -- Peak must exceed target by overshoot_amount
    if peak_val < min_peak then
      return false, compat.format(
        'Peak (%d) does not overshoot target'
          .. ' (%d) by %d semitones',
        peak_val, target, self.overshoot_amount)
    end

    if peak_val <= source then
      return false, 'Melody does not rise from its first note'
    end

    -- One rise, then one fall. The peak may last several notes.
    local falling = false
    for i = 2, #notes do
      local previous = tointeger(notes[i - 1].pitch)
      local current = tointeger(notes[i].pitch)
      if current < previous then
        falling = true
      elseif current > previous and falling then
        return false, compat.format('Note %d rises after the peak', i)
      end
    end

    if self.peak_position then
      local peak = self:_is_inside(#notes) and notes[self.peak_position]
      if not peak or tointeger(peak.pitch) ~= peak_val then
        return false, compat.format('Peak is not at position %d',
          self.peak_position)
      end
    elseif tointeger(notes[#notes].pitch) == peak_val
        and tointeger(notes[#notes - 1].pitch) ~= peak_val then
      return false, 'Peak cannot be first or last note'
    end

    return true
  end,

  -- Whether the peak position is after the first of n notes and before the
  -- last.
  _is_inside = function(self, n)
    return self.peak_position > 1 and self.peak_position < n
  end,

  --- Converts to Z3 constraints.
  -- @tparam OvershootRule self
  -- @tparam GenerationContext ctx The generation context
  -- @treturn z3.expr Z3 constraint expression
  to_z3 = function(self, ctx)
    local pitch_vars = ctx:get_pitch_vars()
    local n = #pitch_vars

    if n < 3 or self.peak_position and not self:_is_inside(n) then
      return ctx:never()
    end

    local source = ctx:pitch_to_z3(self.source_pitch)
    local target = ctx:pitch_to_z3(self.target_pitch)
    local min_peak =
      ctx:int_val(tointeger(self.target_pitch) + self.overshoot_amount)

    -- One rise to a peak and one fall from it; either may hold a pitch.
    local peak_options = List{}
    local first = self.peak_position or 2
    local last = self.peak_position or n - 1
    for peak_idx = first, last do
      local peak_var = pitch_vars[peak_idx]
      local peak_constraints = List{peak_var:ge(min_peak), peak_var:gt(source)}
      for i = 2, n do
        if i <= peak_idx then
          peak_constraints:insert(pitch_vars[i]:ge(pitch_vars[i - 1]))
        else
          peak_constraints:insert(pitch_vars[i]:le(pitch_vars[i - 1]))
        end
      end
      peak_options:insert(ctx:all(peak_constraints))
    end

    return ctx:all(List{
      pitch_vars[1]:eq(source),
      pitch_vars[n]:eq(target),
      ctx:any(peak_options),
    })
  end,

  __tostring = function(self)
    return compat.format('OvershootRule{source=%s, target=%s, overshoot=%d}',
      self.source_pitch, self.target_pitch, self.overshoot_amount)
  end,
}

return _M
