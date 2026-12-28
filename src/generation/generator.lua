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
local rule_module = require 'musica.generation.rule'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local List = llx.List
local tointeger = llx.tointeger
local wrap = llx.coroutine.wrap
local decorated = llx.decorator.decorated

local GenerationContext = context_module.GenerationContext
local Pitch = pitch_module.Pitch
local random_source = util.random_source
local TOLERANCE = rule_module.TOLERANCE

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

--- Whether the precision can express a length.
local function has_length(ctx, length)
  local actual = units_of(ctx, length) / ctx:get_duration_precision()
  return math.abs(actual - length) <= TOLERANCE
end

--- The constraint that a duration is one of some lengths in beats.
local function one_of(ctx, duration, ...)
  local options = List{}
  for _, lengths in ipairs{...} do
    for _, length in ipairs(lengths) do
      if has_length(ctx, length) then
        options:insert(duration:eq(ctx:int_val(units_of(ctx, length))))
      end
    end
  end
  return ctx:any(options)
end

--- The constraint that a duration is a multiple of a unit, in beats.
-- Z3 sees at once when multiples cannot reach a total. Given only lengths to
-- choose from, it would try every combination.
local function multiple_of(ctx, duration, unit, name)
  local multiple = ctx:get_z3_context():int_const(name)
  return ctx:all(List{
    duration:eq(ctx:int_val(units_of(ctx, unit)) * multiple),
    multiple:ge(ctx:int_val(1)),
  })
end

--- Holds the notes to multiples of the shortest written length that the
-- precision has, and few notes to written lengths, as far as the rules allow.
-- @param possible The only durations that notes can have, or nil
-- @return Whether every note is held to a multiple
local function prefer_written_lengths(ctx, possible)
  local durations = ctx:get_duration_vars()
  local unit = NOTE_LENGTHS[1]
  while unit * ctx:get_duration_precision() % 1 ~= 0 do unit = unit * 2 end
  local regular = List{}
  for _, length in ipairs(possible or {}) do
    if length / unit % 1 == 0 then regular:insert(length) end
  end
  local multiples = for_each(durations, function(duration, i)
    -- Asked for multiples among a few other lengths, Z3 can fail with an
    -- overflow, which ends the whole program on Windows.
    if possible then return one_of(ctx, duration, regular) end
    return multiple_of(ctx, duration, unit, 'multiple_' .. i)
  end)
  if not ctx:prefer(ctx:all(multiples)) then
    -- The defaults come first among a few lengths, so there is no more to ask.
    if possible then return false end
    for _, multiple in ipairs(multiples) do ctx:prefer(multiple) end
    return false
  end
  -- With more notes this could take Z3 minutes to rule out.
  if #durations > 0 and #durations <= 8 then
    ctx:prefer(ctx:all(for_each(durations, function(duration)
      return one_of(ctx, duration, NOTE_LENGTHS)
    end)))
  end
  return true
end

--- Adds the first of some bounds that all of the durations can keep.
-- @return The position of the bound in `lengths`, or nil
local function prefer_first_bound(ctx, method, lengths, first, last, step)
  for i = first, last, step do
    if lengths[i] * ctx:get_duration_precision() >= 1 then
      local bound = ctx:int_val(units_of(ctx, lengths[i]))
      if ctx:prefer(ctx:all(for_each(ctx:get_duration_vars(),
          function(duration) return duration[method](duration, bound) end)))
      then return i end
    end
  end
  return nil
end

--- Gives each note a length, one at a time, that is written if it can be.
-- Settling each before the next leaves Z3 only one choice to look at.
local function settle_lengths(ctx)
  local solver = ctx:get_solver()
  if solver:check() ~= 'sat' then return end
  local model = solver:get_model()
  local is_written = {}
  for _, lengths in ipairs{NOTE_LENGTHS, TRIPLET_LENGTHS} do
    for _, length in ipairs(lengths) do
      if has_length(ctx, length) then
        is_written[units_of(ctx, length)] = true
      end
    end
  end
  for _, duration in ipairs(ctx:get_duration_vars()) do
    if not is_written[model:get_value(duration)] then
      solver:push()
      solver:add(one_of(ctx, duration, NOTE_LENGTHS, TRIPLET_LENGTHS))
      if solver:check() == 'sat' then model = solver:get_model() end
      solver:pop()
    end
    solver:add(duration:eq(ctx:int_val(model:get_value(duration))))
  end
end

local function default_lengths(ctx)
  local default = ctx:int_val(units_of(ctx, DEFAULT_DURATION))
  return for_each(ctx:get_duration_vars(), function(duration)
    return duration:eq(default)
  end)
end

--- Gives notes the default length, or else one length, or else like lengths.
-- @param open The constraints that give the default to each note whose length
-- the rules leave open
-- @param is_regular Whether every length is a multiple of a written one
local function prefer_even_lengths(ctx, open, is_regular)
  local durations = ctx:get_duration_vars()
  if #durations == 0 then return end
  local defaults = default_lengths(ctx)
  if ctx:prefer(ctx:all(defaults)) then return end
  -- Only the notes whose own length the rules set may differ from it.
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

  local bounds = List(NOTE_LENGTHS)
  while #bounds < 24 do bounds:insert(bounds[#bounds - 1] * 2) end
  local highest = prefer_first_bound(ctx, 'le', bounds, 1, #bounds, 1)
  prefer_first_bound(ctx, 'ge', bounds, highest or #bounds, 1, -1)
  for _, constraint in ipairs(defaults) do ctx:prefer(constraint) end
  -- Z3 would take long to find that one irregular length rules these out.
  for _, unit in ipairs(is_regular and {1, 0.5, 0.25} or {}) do
    if ctx:prefer(ctx:all(for_each(durations, function(duration, i)
          return multiple_of(ctx, duration, unit, 'coarse_' .. unit .. i)
        end))) then break end
  end
  settle_lengths(ctx)
end

--- Keeps pitches in the default range, unless the rules set one of their own:
-- unless, that is, no melody can reach both of its ends. When the rules limit
-- one end only, the default still limits the other, if that leaves an octave.
-- @treturn number The lowest pitch that a note may have
-- @treturn number The highest
local function prefer_default_range(ctx)
  local pitches = ctx:get_pitch_vars()
  local function reaches(method, number)
    local bound = ctx:int_val(number)
    return ctx:allows(ctx:any(for_each(pitches, function(pitch)
      return pitch[method](pitch, bound)
    end)))
  end
  local function keep(method, number)
    local bound = ctx:int_val(number)
    return ctx:prefer(ctx:all(for_each(pitches, function(pitch)
      return pitch[method](pitch, bound)
    end)))
  end
  if #pitches == 0 then return 0, 127 end
  local is_low_open = reaches('le', DEFAULT_LOWEST)
  local is_high_open = reaches('ge', DEFAULT_HIGHEST)
  -- Whether the rules limit an end shows in how near to it notes can be. A
  -- scale or chord may leave out the very last ones.
  local keeps_low = is_low_open and (is_high_open
    or reaches('le', 5) and reaches('ge', DEFAULT_LOWEST + 12))
  local keeps_high = is_high_open and (is_low_open
    or reaches('ge', 122) and reaches('le', DEFAULT_HIGHEST - 12))
  return keeps_low and keep('ge', DEFAULT_LOWEST) and DEFAULT_LOWEST or 0,
    keeps_high and keep('le', DEFAULT_HIGHEST) and DEFAULT_HIGHEST or 127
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
local function prefer_defaults(ctx, random, open_lengths, is_regular)
  prefer_even_lengths(ctx, open_lengths, is_regular)
  local volume = ctx:int_val(
    math.floor(DEFAULT_VOLUME * ctx:get_volume_precision() + 0.5))
  prefer_each(ctx, for_each(ctx:get_volume_vars(), function(variable)
    return variable:eq(volume)
  end))
  local lowest, highest = prefer_default_range(ctx)
  if random then prefer_random_pitches(ctx, random, lowest, highest) end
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
    local open_lengths = List{}
    local is_regular = false
    local possible
    if solver:check() == 'sat' then
      for _, rule in ipairs(self.rules) do
        possible = possible or rule.enabled and rule:possible_durations() or nil
        local preference = rule.enabled and rule:preference(ctx)
        if preference then ctx:prefer(preference) end
      end
      -- Before any preference takes the default away from a note.
      for _, constraint in ipairs(default_lengths(ctx)) do
        if ctx:allows(constraint) then open_lengths:insert(constraint) end
      end
      -- First the notes that can be longer than this, since a length that the
      -- rules set may not be a multiple of a written one.
      local shortest = ctx:int_val(math.max(units_of(ctx, SHORTEST), 1))
      prefer_each(ctx, for_each(ctx:get_duration_vars(),
        function(duration) return duration:ge(shortest) end))
      -- Holding to written lengths also keeps generate_all from trying every
      -- thousandth of a beat.
      is_regular = prefer_written_lengths(ctx, possible)
    end
    return function()
      if solver:check() ~= 'sat' then return nil end
      -- What is added here applies to this solution only.
      solver:push()
      prefer_defaults(ctx, random, open_lengths, is_regular)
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
