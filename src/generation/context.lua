-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Generation context managing Z3 variables and music mappings.
-- The GenerationContext bridges between musical concepts (Pitch, Note, Figure)
-- and Z3 constraint solving. It creates Z3 variables for each note position
-- and handles conversion between music objects and Z3 values.
-- @module musica.generation.context

-- Require z3 before llx to avoid strict mode conflicts
local z3 = require 'z3'
local beat = require 'musica.beat'
local llx = require 'llx'
local compat = require 'llx.compat'

-- Require individual musica modules to avoid circular dependency
-- (musica.init now includes musica.generation)
local figure_module = require 'musica.figure'
local note_module = require 'musica.note'
local pitch_module = require 'musica.pitch'
local rule_module = require 'musica.generation.rule'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local exact_beats = beat.exact_beats
local List = llx.List
local tointeger = llx.tointeger

local Figure = figure_module.Figure
local Note = note_module.Note
local Pitch = pitch_module.Pitch
local TOLERANCE = rule_module.TOLERANCE

local function raise_unreachable(value, precision)
  error(compat.format('Generation: a precision of %s cannot express %s',
    precision, value), 0)
end

--- Converts a real value to a whole number of units.
local function quantize(value, precision)
  local nearest = math.floor(value * precision + 0.5)
  if math.abs(nearest / precision - value) > TOLERANCE then
    raise_unreachable(value, precision)
  end
  return nearest
end

--- Generation context for Z3 constraint solving.
-- Manages Z3 variables for pitch, duration, and volume of each note position.
-- @type GenerationContext
GenerationContext = class 'GenerationContext' {
  --- Creates a new GenerationContext.
  -- @tparam GenerationContext self
  -- @tparam table args Configuration table
  -- @tparam number args.num_notes Number of notes to generate
  -- @tparam[opt=1000] number args.duration_precision
  -- Multiplier for duration (Z3 uses integers)
  -- @tparam[opt=1000] number args.volume_precision
  -- Multiplier for volume (Z3 uses integers)
  __init = function(self, args)
    args = args or {}
    self.z3_ctx = z3.Context()
    self.solver = z3.Solver(self.z3_ctx)

    -- Configuration
    self.num_notes = args.num_notes or 8
    -- Precision multipliers for converting floats to integers
    -- Duration and volume are stored as integers: real_value * precision
    self.duration_precision = args.duration_precision or 1000
    self.volume_precision = args.volume_precision or 1000

    -- Z3 variables for each note position
    self.pitch_vars = List{}
    self.duration_vars = List{}
    self.volume_vars = List{}

    -- Create variables
    self:_create_variables()
  end,

  --- Creates Z3 variables for each note position.
  -- @tparam GenerationContext self
  _create_variables = function(self)
    for i = 1, self.num_notes do
      -- Pitch as integer (MIDI number)
      local pitch_var = self.z3_ctx:int_const(compat.format("pitch_%d", i))
      self.pitch_vars:insert(pitch_var)
      -- MIDI has notes 0 to 127
      self.solver:add(pitch_var:ge(self.z3_ctx:int_val(0)))
      self.solver:add(pitch_var:le(self.z3_ctx:int_val(127)))

      -- Duration as integer (real duration * precision)
      local duration_var = self.z3_ctx:int_const(
        compat.format("duration_%d", i))
      self.duration_vars:insert(duration_var)
      -- Duration must be positive
      self.solver:add(duration_var:gt(self.z3_ctx:int_val(0)))

      -- Volume as integer (real volume * precision,
      -- range 0-1 maps to 0-precision)
      local volume_var = self.z3_ctx:int_const(compat.format("volume_%d", i))
      self.volume_vars:insert(volume_var)
      -- Volume must be in range [0, precision] (maps to [0.0, 1.0])
      self.solver:add(volume_var:ge(self.z3_ctx:int_val(0)))
      self.solver:add(volume_var:le(self.z3_ctx:int_val(self.volume_precision)))
    end
  end,

  --- Gets the Z3 context.
  -- @tparam GenerationContext self
  -- @treturn z3.Context The Z3 context
  get_z3_context = function(self)
    return self.z3_ctx
  end,

  --- Gets the Z3 solver.
  -- @tparam GenerationContext self
  -- @treturn z3.Solver The Z3 solver
  get_solver = function(self)
    return self.solver
  end,

  --- Gets pitch variable at index (1-based).
  -- @tparam GenerationContext self
  -- @tparam number index 1-based index
  -- @treturn z3.expr The Z3 integer variable for pitch at this position
  pitch_at = function(self, index)
    return self.pitch_vars[index]
  end,

  --- Gets all pitch variables.
  -- @tparam GenerationContext self
  -- @treturn List List of Z3 integer variables
  get_pitch_vars = function(self)
    return self.pitch_vars
  end,

  --- Gets duration variable at index (1-based).
  -- @tparam GenerationContext self
  -- @tparam number index 1-based index
  -- @treturn z3.expr The Z3 integer variable for duration at this position
  duration_at = function(self, index)
    return self.duration_vars[index]
  end,

  --- Gets all duration variables.
  -- @tparam GenerationContext self
  -- @treturn List List of Z3 integer variables
  get_duration_vars = function(self)
    return self.duration_vars
  end,

  --- Gets volume variable at index (1-based).
  -- @tparam GenerationContext self
  -- @tparam number index 1-based index
  -- @treturn z3.expr The Z3 integer variable for volume at this position
  volume_at = function(self, index)
    return self.volume_vars[index]
  end,

  --- Gets all volume variables.
  -- @tparam GenerationContext self
  -- @treturn List List of Z3 integer variables
  get_volume_vars = function(self)
    return self.volume_vars
  end,

  --- Gets the number of notes.
  -- @tparam GenerationContext self
  -- @treturn number Number of note positions
  get_num_notes = function(self)
    return self.num_notes
  end,

  --- Gets the duration precision multiplier.
  -- @tparam GenerationContext self
  -- @treturn number The precision multiplier
  get_duration_precision = function(self)
    return self.duration_precision
  end,

  --- Gets the volume precision multiplier.
  -- @tparam GenerationContext self
  -- @treturn number The precision multiplier
  get_volume_precision = function(self)
    return self.volume_precision
  end,

  --- Adds a constraint to the solver.
  -- @tparam GenerationContext self
  -- @tparam z3.expr|nil constraint The Z3 constraint to add; nil adds none
  add_constraint = function(self, constraint)
    if constraint then self.solver:add(constraint) end
  end,

  --- Joins constraints that must all hold.
  -- @tparam GenerationContext self
  -- @tparam List constraints
  -- @treturn z3.expr|nil The conjunction, or nil (no constraint) for none
  all = function(self, constraints)
    if #constraints < 2 then return constraints[1] end
    return z3.And(compat.unpack(constraints))
  end,

  --- Joins constraints of which at least one must hold.
  -- @tparam GenerationContext self
  -- @tparam List constraints
  -- @treturn z3.expr The disjunction, which nothing satisfies for none
  any = function(self, constraints)
    if #constraints == 0 then return self:never() end
    if #constraints == 1 then return constraints[1] end
    return z3.Or(compat.unpack(constraints))
  end,

  --- Returns the constraint that another does not hold.
  -- @tparam GenerationContext self
  -- @tparam z3.expr constraint
  -- @treturn z3.expr
  negate = function(self, constraint)
    return z3.Not(constraint)
  end,

  --- Returns a constraint that nothing satisfies.
  -- @tparam GenerationContext self
  -- @treturn z3.expr
  never = function(self)
    return self.z3_ctx:bool_val(false)
  end,

  --- Whether a solution remains with a constraint, which is not added.
  -- @tparam GenerationContext self
  -- @tparam z3.expr constraint
  -- @treturn boolean
  allows = function(self, constraint)
    self.solver:push()
    self:add_constraint(constraint)
    local result = self.solver:check() == 'sat'
    self.solver:pop()
    return result
  end,

  --- Adds a constraint only if a solution remains with it.
  -- @tparam GenerationContext self
  -- @tparam z3.expr constraint
  -- @treturn boolean true if it was added
  prefer = function(self, constraint)
    local is_allowed = self:allows(constraint)
    if is_allowed then self:add_constraint(constraint) end
    return is_allowed
  end,

  --- Converts a Pitch to a Z3 integer value.
  -- @tparam GenerationContext self
  -- @tparam Pitch pitch The pitch to convert
  -- @treturn z3.expr Z3 integer literal
  pitch_to_z3 = function(self, pitch)
    return self.z3_ctx:int_val(tointeger(pitch))
  end,

  --- Creates a Z3 integer value.
  -- @tparam GenerationContext self
  -- @tparam number value The integer value
  -- @treturn z3.expr Z3 integer literal
  int_val = function(self, value)
    return self.z3_ctx:int_val(value)
  end,

  --- Converts a Z3 model integer value to a Pitch.
  -- @tparam GenerationContext self
  -- @tparam number value The MIDI note number
  -- @treturn Pitch The corresponding pitch
  z3_to_pitch = function(self, value)
    return Pitch{midi_index = value}
  end,

  --- Converts a duration Z3 value to a real number.
  -- @tparam GenerationContext self
  -- @tparam number value The Z3 integer value
  -- @treturn number The real duration
  z3_to_duration = function(self, value)
    return value / self.duration_precision
  end,

  --- Converts a real duration to a Z3 integer value.
  -- @tparam GenerationContext self
  -- @tparam number duration The real duration
  -- @treturn z3.expr Z3 integer literal
  duration_to_z3 = function(self, duration)
    return self.z3_ctx:int_val(
      quantize(duration, self.duration_precision))
  end,

  --- The constraint that a value counts as being from `low` to `high`.
  -- It allows for the rounding to whole units just as Rule:validate does.
  -- @tparam GenerationContext self
  -- @tparam z3.expr expression A number of units
  -- @tparam[opt] number low
  -- @tparam[opt] number high The same as `low` for a single value, which raises
  -- when the precision cannot express it
  -- @tparam number precision Units to 1
  -- @tparam[opt] number tolerance
  -- @treturn z3.expr|nil
  between = function(self, expression, low, high, precision, tolerance)
    tolerance = tolerance or TOLERANCE
    local constraints = List{}
    local lowest = low and math.ceil((low - tolerance) * precision)
    local highest = high and math.floor((high + tolerance) * precision)
    if low and low == high and lowest > highest then
      raise_unreachable(low, precision)
    end
    if low then constraints:insert(expression:ge(self:int_val(lowest))) end
    if high then constraints:insert(expression:le(self:int_val(highest))) end
    return self:all(constraints)
  end,

  --- Converts a volume Z3 value to a real number.
  -- @tparam GenerationContext self
  -- @tparam number value The Z3 integer value
  -- @treturn number The real volume (0.0-1.0)
  z3_to_volume = function(self, value)
    return value / self.volume_precision
  end,

  --- Converts a real volume to a Z3 integer value.
  -- @tparam GenerationContext self
  -- @tparam number volume The real volume (0.0-1.0)
  -- @treturn z3.expr Z3 integer literal
  volume_to_z3 = function(self, volume)
    return self.z3_ctx:int_val(
      quantize(volume, self.volume_precision))
  end,

  --- Builds a Figure from the current Z3 model.
  -- @tparam GenerationContext self
  -- @tparam z3.Model model The Z3 model with solution values
  -- @treturn Figure A figure with notes matching the solution
  build_figure = function(self, model)
    local notes = List{}
    local time = 0

    for i = 1, self.num_notes do
      local pitch_val = model:get_value(self.pitch_vars[i])
      local pitch = self:z3_to_pitch(pitch_val)

      local duration_val = model:get_value(self.duration_vars[i])
      local duration = self:z3_to_duration(duration_val)

      local volume_val = model:get_value(self.volume_vars[i])
      local volume = self:z3_to_volume(volume_val)

      local note = Note{
        pitch = pitch,
        time = time,
        duration = duration,
        volume = volume,
      }
      notes:insert(note)
      time = exact_beats(time + duration)
    end

    return Figure{duration = time, notes = notes}
  end,

  __tostring = function(self)
    return compat.format('GenerationContext{num_notes=%d}', self.num_notes)
  end,
}

return _M
