-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Generator for musical figures using Z3 constraint solving.
-- The Generator takes a collection of Rules and uses Z3 to find note
-- sequences that satisfy all constraints. It supports both single-solution
-- generation and enumeration of all possible solutions.
-- @module musica.generation.generator

local llx = require 'llx'
local compat = require 'llx.compat'
local context_module = require 'musica.generation.context'
local pitch_module = require 'musica.pitch'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List
local tointeger = llx.tointeger
local wrap = llx.coroutine.wrap
local decorated = llx.decorator.decorated

local GenerationContext = context_module.GenerationContext
local Pitch = pitch_module.Pitch

-- The values given to notes when the rules leave them open.
local DEFAULT_DURATION = 1
local DEFAULT_VOLUME = 0.8
local DEFAULT_LOWEST = tointeger(Pitch.c3)
local DEFAULT_HIGHEST = tointeger(Pitch.c6)

-- The lengths, in beats, of notes and dotted notes down to a sixteenth.
local NOTE_LENGTHS = {0.25, 0.375, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6}

--- Returns a function that gives a whole number from low to high.
-- Unlike math.random, it gives the same numbers on every Lua.
local function random_source(seed)
  local state = math.floor(seed) % 2147483646 + 1
  local function advance()
    -- Exact in a double, which is all that Lua 5.1 has.
    state = state * 48271 % 2147483647
    return state
  end
  -- Seeds close together start with numbers close together.
  for _ = 1, 8 do advance() end
  return function(low, high)
    return low + advance() % (high - low + 1)
  end
end

--- Adds all of the constraints if they can hold together, and otherwise each
-- that can hold with those before it.
local function prefer_each(ctx, constraints)
  if #constraints == 0 or ctx:prefer(ctx:all(constraints)) then return end
  for _, constraint in ipairs(constraints) do
    ctx:prefer(constraint)
  end
end

local function note_length_constraints(ctx)
  local lengths = List{}
  for _, length in ipairs(NOTE_LENGTHS) do
    lengths:insert(math.floor(length * ctx:get_duration_precision() + 0.5))
  end
  local constraints = List{}
  for _, duration_var in ipairs(ctx:get_duration_vars()) do
    local options = List{}
    for _, length in ipairs(lengths) do
      options:insert(duration_var:eq(ctx:int_val(length)))
    end
    constraints:insert(ctx:any(options))
  end
  return constraints
end

--- Picks a pitch for each note at random, by halving the range it may have.
local function prefer_random_pitches(ctx, random)
  local pitch_vars = ctx:get_pitch_vars()
  local order = {}
  for i = 1, #pitch_vars do
    local j = random(1, i)
    order[i] = order[j]
    order[j] = i
  end
  for _, i in ipairs(order) do
    local low, high = DEFAULT_LOWEST, DEFAULT_HIGHEST
    while low < high do
      local middle = random(low, high - 1)
      local upper = random(0, 1) == 1
      local value = ctx:int_val(middle)
      local held = ctx:prefer(upper and pitch_vars[i]:gt(value)
                              or not upper and pitch_vars[i]:le(value))
      if upper == held then low = middle + 1 else high = middle end
    end
  end
end

--- Narrows the solver to defaults, as far as the rules allow.
local function prefer_defaults(ctx, random)
  local lengths, volumes, ranges = List{}, List{}, List{}
  local precision = ctx:get_duration_precision()
  local length = ctx:int_val(math.floor(DEFAULT_DURATION * precision + 0.5))
  local volume = ctx:int_val(
    math.floor(DEFAULT_VOLUME * ctx:get_volume_precision() + 0.5))
  for i, pitch_var in ipairs(ctx:get_pitch_vars()) do
    lengths:insert(ctx:duration_at(i):eq(length))
    volumes:insert(ctx:volume_at(i):eq(volume))
    ranges:insert(pitch_var:ge(ctx:int_val(DEFAULT_LOWEST)))
    ranges:insert(pitch_var:le(ctx:int_val(DEFAULT_HIGHEST)))
  end
  prefer_each(ctx, lengths)
  prefer_each(ctx, volumes)
  prefer_each(ctx, ranges)
  if random then prefer_random_pitches(ctx, random) end
end

--- Generator for musical figures via constraint solving.
-- @type Generator
Generator = class 'Generator' {
  --- Creates a new Generator.
  -- @tparam Generator self
  -- @tparam table args Configuration table
  -- @tparam[opt] List args.rules List of Rule objects
  -- @tparam[opt] table args.context Context configuration
  -- (passed to GenerationContext)
  -- @tparam[opt=100] number args.max_solutions Maximum solutions to enumerate
  -- @tparam[opt] number args.seed A whole number that varies the pitches; the
  -- same seed gives the same results
  -- @tparam[opt={'pitch','duration'}] table args.distinct_by What two results
  -- of generate_all may differ in: any of 'pitch', 'duration' and 'volume'
  __init = function(self, args)
    args = args or {}
    self.rules = List(args.rules or {})
    self.context_args = args.context or {}
    self.max_solutions = args.max_solutions or 100
    self.seed = args.seed
    self.distinct_by = args.distinct_by or {'pitch', 'duration'}
    for _, property in ipairs(self.distinct_by) do
      if property ~= 'pitch' and property ~= 'duration'
          and property ~= 'volume' then
        error('Generator: cannot be distinct by ' .. tostring(property), 2)
      end
    end
  end,

  --- Adds a rule to the generator.
  -- @tparam Generator self
  -- @tparam Rule rule The rule to add
  add_rule = function(self, rule)
    self.rules:insert(rule)
  end,

  --- Creates a new generation context and applies all rules.
  -- @tparam Generator self
  -- @treturn GenerationContext The configured context
  _setup_context = function(self)
    local ctx = GenerationContext(self.context_args)

    -- Apply all enabled rules to the context
    for i, rule in ipairs(self.rules) do
      if rule.enabled then
        local constraint = rule:to_z3(ctx)
        if constraint then
          ctx:add_constraint(constraint)
        end
      end
    end

    return ctx
  end,

  --- Sets up the choices the rules leave open.
  -- @treturn function Chooses the solution to take: it narrows the solver to
  -- musical values and returns the figure, or nil if there is no solution
  -- @treturn GenerationContext
  _setup_choices = function(self)
    local ctx = self:_setup_context()
    local solver = ctx:get_solver()
    local random = self.seed and random_source(self.seed)
    -- Written note lengths, unless the rules rule them out. Holding to them
    -- keeps generate_all from trying every thousandth of a beat.
    if solver:check() == 'sat' then
      prefer_each(ctx, note_length_constraints(ctx))
    end
    return function()
      if solver:check() ~= 'sat' then return nil end
      -- What is added here applies to this solution only.
      solver:push()
      prefer_defaults(ctx, random)
      solver:check()
      local model = solver:get_model()
      local figure = ctx:build_figure(model)
      solver:pop()
      return figure, model
    end, ctx
  end,

  --- Generates a single solution.
  -- What the rules leave open gets a default where the rules allow it: notes of
  -- one beat, at a volume of 0.8, from C3 to C6. Pitches are always notes that
  -- MIDI has. The result is the same each time unless the seed is changed.
  -- @tparam Generator self
  -- @treturn Figure|nil A valid figure, or nil if unsatisfiable
  generate_one = function(self)
    return (self:_setup_choices()())
  end,

  --- Generates all solutions (up to max_solutions).
  -- Returns an iterator that yields (index, figure) pairs. Each differs from
  -- the others in a property named by `distinct_by`.
  -- @tparam Generator self
  -- @treturn function Iterator function
  [decorated('generate_all', wrap)] = function(self)
    local choose, ctx = self:_setup_choices()
    local variables = {
      pitch = ctx:get_pitch_vars(),
      duration = ctx:get_duration_vars(),
      volume = ctx:get_volume_vars(),
    }

    for count = 1, self.max_solutions do
      local figure, model = choose()
      if not figure then break end

      -- The next solution must differ in at least one variable
      local differences = List{}
      for _, property in ipairs(self.distinct_by) do
        for _, variable in ipairs(variables[property]) do
          differences:insert(
            variable:ne(ctx:int_val(model:get_value(variable))))
        end
      end
      ctx:add_constraint(ctx:any(differences))

      coroutine.yield(count, figure)
    end
  end,

  --- Validates a figure against all rules.
  -- @tparam Generator self
  -- @tparam Figure figure The figure to validate
  -- @treturn boolean true if all rules pass
  -- @treturn List List of {rule=Rule, error=string} for failed rules
  validate = function(self, figure)
    local failures = List{}
    for i, rule in ipairs(self.rules) do
      if rule.enabled then
        local ok, err = rule:validate(figure)
        if not ok then
          failures:insert({rule = rule, error = err})
        end
      end
    end
    return #failures == 0, failures
  end,

  __tostring = function(self)
    return compat.format('Generator{rules=%d, max_solutions=%d}',
      #self.rules, self.max_solutions)
  end,
}

return _M
