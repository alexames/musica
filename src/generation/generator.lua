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

-- The lengths, in beats, of notes and dotted notes from a thirty-second up.
local NOTE_LENGTHS = {0.125, 0.25, 0.375, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6}
-- Those of triplets, for when the rules do not go with the others.
local TRIPLET_LENGTHS = {1 / 6, 1 / 3, 2 / 3, 4 / 3}
-- Shorter notes are only made when nothing else will do.
local SHORTEST = 0.0625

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

--- Calls make_constraint with each variable, and collects the results.
local function for_each(variables, make_constraint)
  local constraints = List{}
  for i, variable in ipairs(variables) do
    constraints:insert(make_constraint(variable, i))
  end
  return constraints
end

local function units_of(ctx, length)
  return math.floor(length * ctx:get_duration_precision() + 0.5)
end

--- The constraint that a duration is one of some lengths in beats.
local function one_of(ctx, duration, ...)
  local options = List{}
  for _, lengths in ipairs{...} do
    for _, length in ipairs(lengths) do
      options:insert(duration:eq(ctx:int_val(units_of(ctx, length))))
    end
  end
  return ctx:any(options)
end

--- Holds every note to a written length, if the rules allow it.
-- @treturn boolean Whether they do
local function prefer_written_lengths(ctx)
  local durations = ctx:get_duration_vars()
  local precision = ctx:get_duration_precision()
  local unit = NOTE_LENGTHS[1]
  while unit * precision % 1 ~= 0 do unit = unit * 2 end
  -- As multiples of a unit, Z3 sees at once when they cannot reach a total.
  -- Given only the lengths to choose from, it would try every combination.
  local longest = NOTE_LENGTHS[#NOTE_LENGTHS]
  local multiples = List{}
  for i, duration in ipairs(durations) do
    local multiple = ctx:get_z3_context():int_const('multiple_' .. i)
    multiples:insert(duration:eq(ctx:int_val(unit * precision) * multiple))
    multiples:insert(multiple:ge(ctx:int_val(1)))
    multiples:insert(multiple:le(ctx:int_val(longest / unit)))
  end
  if #multiples == 0 or not ctx:prefer(ctx:all(multiples)) then
    return false
  end
  prefer_each(ctx, for_each(durations, function(duration)
    return one_of(ctx, duration, NOTE_LENGTHS)
  end))
  return true
end

--- Adds the first of some bounds that all of the durations can keep.
local function prefer_first_bound(ctx, method, lengths)
  for _, length in ipairs(lengths) do
    if length * ctx:get_duration_precision() >= 1 then
      local bound = ctx:int_val(units_of(ctx, length))
      if ctx:prefer(ctx:all(for_each(ctx:get_duration_vars(),
          function(duration) return duration[method](duration, bound) end)))
      then return end
    end
  end
end

--- Gives notes the default length, or else one length, or else like lengths.
local function prefer_even_lengths(ctx, is_written)
  local durations = ctx:get_duration_vars()
  if #durations == 0 then return end
  local default = ctx:int_val(units_of(ctx, DEFAULT_DURATION))
  local defaults = for_each(durations, function(duration)
    return duration:eq(default)
  end)
  if ctx:prefer(ctx:all(defaults)) then return end
  -- Only the notes whose own length the rules set may differ from it.
  local open = List{}
  for _, constraint in ipairs(defaults) do
    if ctx:allows(constraint) then open:insert(constraint) end
  end
  if #open > 0 and ctx:prefer(ctx:all(open)) then return end

  local equal = for_each(durations, function(duration)
    return duration:eq(durations[1])
  end)
  if ctx:prefer(ctx:all(equal)) then
    -- The length nearest to the default.
    for _, length in ipairs{0.5, 2, 0.25, 0.75, 1.5, 0.125} do
      if ctx:prefer(durations[1]:eq(ctx:int_val(units_of(ctx, length)))) then
        return
      end
    end
    return
  end
  prefer_first_bound(ctx, 'le', NOTE_LENGTHS)
  prefer_first_bound(ctx, 'ge', {1, 0.75, 0.5, 0.375, 0.25, 0.125})
  for i, constraint in ipairs(defaults) do
    if not ctx:prefer(constraint) and not is_written then
      ctx:prefer(one_of(ctx, durations[i], NOTE_LENGTHS, TRIPLET_LENGTHS))
    end
  end
end

--- Keeps pitches in the default range, unless the rules set one of their own:
-- unless, that is, no melody can reach both of its ends.
-- @treturn boolean Whether it did
local function prefer_default_range(ctx)
  local lowest = ctx:int_val(DEFAULT_LOWEST)
  local highest = ctx:int_val(DEFAULT_HIGHEST)
  local pitches = ctx:get_pitch_vars()
  local function reaches(method, bound)
    return ctx:allows(ctx:any(for_each(pitches, function(pitch)
      return pitch[method](pitch, bound)
    end)))
  end
  if not (reaches('le', lowest) and reaches('ge', highest)) then
    return false
  end
  return ctx:prefer(ctx:all(for_each(pitches, function(pitch)
    return ctx:all(List{pitch:ge(lowest), pitch:le(highest)})
  end)))
end

--- Picks a pitch for each note at random, by halving the range it may have.
local function prefer_random_pitches(ctx, random, low_limit, high_limit)
  local pitches = ctx:get_pitch_vars()
  local solver = ctx:get_solver()
  local order = {}
  for i = 1, #pitches do
    local j = random(1, i)
    order[i] = order[j]
    order[j] = i
  end
  if solver:check() ~= 'sat' then return end
  local model = solver:get_model()
  for _, i in ipairs(order) do
    local pitch = pitches[i]
    local low, high = low_limit, high_limit
    while low < high do
      local middle = random(low, high - 1)
      local upper = random(0, 1) == 1
      local value = ctx:int_val(middle)
      local above, below = pitch:gt(value), pitch:le(value)
      if (model:get_value(pitch) > middle) ~= upper then
        -- The last solution is on the other side. Is there one on this side?
        solver:push()
        solver:add(upper and above or below)
        if solver:check() == 'sat' then
          model = solver:get_model()
        else
          upper = not upper
        end
        solver:pop()
      end
      solver:add(upper and above or below)
      if upper then low = middle + 1 else high = middle end
    end
  end
end

--- Narrows the solver to defaults, as far as the rules allow.
local function prefer_defaults(ctx, random, is_written)
  prefer_even_lengths(ctx, is_written)
  local volume = ctx:int_val(
    math.floor(DEFAULT_VOLUME * ctx:get_volume_precision() + 0.5))
  prefer_each(ctx, for_each(ctx:get_volume_vars(), function(variable)
    return variable:eq(volume)
  end))
  local has_range = prefer_default_range(ctx)
  if random then
    prefer_random_pitches(ctx, random, has_range and DEFAULT_LOWEST or 0,
                          has_range and DEFAULT_HIGHEST or 127)
  end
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
    local is_written = false
    if solver:check() == 'sat' then
      for _, rule in ipairs(self.rules) do
        local preference = rule.enabled and rule:preference(ctx)
        if preference then ctx:prefer(preference) end
      end
      -- Holding to written lengths also keeps generate_all from trying every
      -- thousandth of a beat.
      is_written = prefer_written_lengths(ctx)
      if not is_written then
        local shortest = ctx:int_val(math.max(units_of(ctx, SHORTEST), 1))
        prefer_each(ctx, for_each(ctx:get_duration_vars(),
          function(duration) return duration:ge(shortest) end))
      end
    end
    return function()
      if solver:check() ~= 'sat' then return nil end
      -- What is added here applies to this solution only.
      solver:push()
      prefer_defaults(ctx, random, is_written)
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
