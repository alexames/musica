-- Integration tests for Generator
-- Usage: lua tests/test_generator.lua

-- z3 is not required here, so that this also tests that musica.generation can
-- load it by itself.

local unit = require 'llx.unit'
local llx = require 'llx'

-- Load individual modules
local Figure = require('musica.figure').Figure
local Direction = require('musica.direction').Direction
local Mode = require('musica.mode').Mode
local Pitch = require('musica.pitch').Pitch
local Scale = require('musica.scale').Scale

local generation = require 'musica.generation'

_ENV = unit.create_test_env(_ENV)

local tointeger = llx.tointeger

local Generator = generation.Generator
local GenerationContext = generation.GenerationContext
local InScaleRule = generation.InScaleRule
local MonotonicPitchRule = generation.MonotonicPitchRule
local AscendingPitchRule = generation.AscendingPitchRule
local StartOnPitchRule = generation.StartOnPitchRule
local EndOnPitchRule = generation.EndOnPitchRule
local MaxIntervalRule = generation.MaxIntervalRule
local PitchRangeRule = generation.PitchRangeRule
local DurationRangeRule = generation.DurationRangeRule
local VolumeRangeRule = generation.VolumeRangeRule
local FixedDurationRule = generation.FixedDurationRule
local FixedVolumeRule = generation.FixedVolumeRule
local TotalDurationRule = generation.TotalDurationRule

describe('GenerationContext', function()
  it('should create Z3 variables for each note position', function()
    local ctx = GenerationContext{num_notes = 4}

    expect(ctx:get_num_notes()).to.be_equal_to(4)
    expect(#ctx:get_pitch_vars()).to.be_equal_to(4)
    expect(#ctx:get_duration_vars()).to.be_equal_to(4)
    expect(#ctx:get_volume_vars()).to.be_equal_to(4)
  end)

  it('should convert pitches to Z3 values', function()
    local ctx = GenerationContext{num_notes = 2}
    local z3_val = ctx:pitch_to_z3(Pitch.c4)

    expect(z3_val).to_not.be_nil()
  end)

  it('should convert durations to Z3 values', function()
    local ctx = GenerationContext{num_notes = 2}
    local z3_val = ctx:duration_to_z3(0.5)
    local back = ctx:z3_to_duration(500)

    expect(z3_val).to_not.be_nil()
    expect(back).to.be_equal_to(0.5)
  end)

  it('should convert volumes to Z3 values', function()
    local ctx = GenerationContext{num_notes = 2}
    local z3_val = ctx:volume_to_z3(0.75)
    local back = ctx:z3_to_volume(750)

    expect(z3_val).to_not.be_nil()
    expect(back).to.be_equal_to(0.75)
  end)
end)

describe('Generator', function()
  it('should generate a simple ascending scale passage', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        AscendingPitchRule{strict = true},
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.g4},
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.c5},
        DurationRangeRule{min_duration = 0.5, max_duration = 1.0},
        VolumeRangeRule{min_volume = 0.5, max_volume = 1.0},
      },
      context = {
        num_notes = 5,
      },
    }

    local figure = generator:generate_one()
    expect(figure).to_not.be_nil()
    expect(#figure.notes).to.be_equal_to(5)

    -- Verify first and last notes
    expect(tointeger(figure.notes[1].pitch)).to.be_equal_to(tointeger(Pitch.c4))
    expect(tointeger(figure.notes[5].pitch)).to.be_equal_to(tointeger(Pitch.g4))

    -- Verify ascending order
    for i = 2, #figure.notes do
      local prev = tointeger(figure.notes[i-1].pitch)
      local curr = tointeger(figure.notes[i].pitch)
      expect(curr).to.be_greater_than(prev)
    end

    -- Validate the generated figure passes all rules
    local ok, failures = generator:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should return nil for unsatisfiable constraints', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        AscendingPitchRule{strict = true},
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.b3},  -- B3 < C4, can't ascend to it
        PitchRangeRule{min_pitch = Pitch.c3, max_pitch = Pitch.c5},
        DurationRangeRule{min_duration = 0.5, max_duration = 1.0},
      },
      context = {
        num_notes = 4,
      },
    }

    local figure = generator:generate_one()
    expect(figure).to.be_nil()
  end)

  it('should enumerate multiple distinct solutions', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.e4},
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.g4},
        -- Fix duration and volume to reduce solution space
        DurationRangeRule{min_duration = 1.0, max_duration = 1.0},
        VolumeRangeRule{min_volume = 1.0, max_volume = 1.0},
      },
      context = {
        num_notes = 3,
      },
      max_solutions = 20,
    }

    local solutions = llx.List{}
    for i, figure in generator:generate_all() do
      solutions:insert(figure)
    end

    expect(#solutions).to.be_greater_than(1)

    -- All solutions should be valid
    for i, figure in ipairs(solutions) do
      local ok, _ = generator:validate(figure)
      expect(ok).to.be_truthy()
    end

    -- All solutions should start on C4 and end on E4
    for i, figure in ipairs(solutions) do
      expect(tointeger(figure.notes[1].pitch))
        .to.be_equal_to(tointeger(Pitch.c4))
      expect(tointeger(figure.notes[3].pitch))
        .to.be_equal_to(tointeger(Pitch.e4))
    end
  end)

  it('should validate figures correctly', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        StartOnPitchRule{pitch = Pitch.c4},
      },
    }

    -- Create a valid figure manually
    local valid_figure = Figure{
      duration = 3,
      melody = {
        {pitch = Pitch.c4, duration = 1, volume = 1},
        {pitch = Pitch.e4, duration = 1, volume = 1},
        {pitch = Pitch.g4, duration = 1, volume = 1},
      }
    }

    local ok, failures = generator:validate(valid_figure)
    expect(ok).to.be_truthy()
    expect(#failures).to.be_equal_to(0)
  end)

  it('should report validation failures', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        StartOnPitchRule{pitch = Pitch.c4},
      },
    }

    -- Create an invalid figure (starts on D, has C#)
    local invalid_figure = Figure{
      duration = 3,
      melody = {
        {pitch = Pitch.d4, duration = 1, volume = 1},  -- Wrong start
        {pitch = Pitch.csharp4, duration = 1, volume = 1},  -- Not in scale
        {pitch = Pitch.g4, duration = 1, volume = 1},
      }
    }

    local ok, failures = generator:validate(invalid_figure)
    expect(ok).to.be_falsy()
    expect(#failures).to.be_equal_to(2)  -- Both rules should fail
  end)

  it('should respect max_solutions limit', function()
    local generator = Generator{
      rules = {
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.e4},
        -- Fix duration and volume to limit solution space
        DurationRangeRule{min_duration = 1.0, max_duration = 1.0},
        VolumeRangeRule{min_volume = 1.0, max_volume = 1.0},
      },
      context = {
        num_notes = 2,
      },
      max_solutions = 3,
    }

    local count = 0
    for i, figure in generator:generate_all() do
      count = count + 1
    end

    expect(count).to.be_less_than_or_equal(3)
  end)

  it('should use fixed duration and volume rules', function()
    local generator = Generator{
      rules = {
        StartOnPitchRule{pitch = Pitch.c4},
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.g4},
        FixedDurationRule{index = 1, duration = 0.5},
        FixedDurationRule{index = 2, duration = 0.25},
        FixedDurationRule{index = 3, duration = 1.0},
        FixedVolumeRule{index = 1, volume = 0.8},
        FixedVolumeRule{index = 2, volume = 0.6},
        FixedVolumeRule{index = 3, volume = 1.0},
      },
      context = {
        num_notes = 3,
      },
    }

    local figure = generator:generate_one()
    expect(figure).to_not.be_nil()

    expect(figure.notes[1].duration).to.be_equal_to(0.5)
    expect(figure.notes[2].duration).to.be_equal_to(0.25)
    expect(figure.notes[3].duration).to.be_equal_to(1.0)

    expect(figure.notes[1].volume).to.be_equal_to(0.8)
    expect(figure.notes[2].volume).to.be_equal_to(0.6)
    expect(figure.notes[3].volume).to.be_equal_to(1.0)
  end)

  it('should combine multiple rule types', function()
    local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

    local generator = Generator{
      rules = {
        InScaleRule{scale = c_major},
        AscendingPitchRule{strict = true},
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.c5},
        MaxIntervalRule{max_semitones = 4},  -- No leaps larger than major third
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.c5},
        DurationRangeRule{min_duration = 0.5, max_duration = 1.0},
        VolumeRangeRule{min_volume = 0.5, max_volume = 1.0},
      },
      context = {
        num_notes = 8,
      },
    }

    local figure = generator:generate_one()
    expect(figure).to_not.be_nil()

    -- Verify all constraints
    local ok, _ = generator:validate(figure)
    expect(ok).to.be_truthy()

    -- Verify no large leaps
    for i = 2, #figure.notes do
      local prev = tointeger(figure.notes[i-1].pitch)
      local curr = tointeger(figure.notes[i].pitch)
      expect(math.abs(curr - prev)).to.be_less_than_or_equal(4)
    end
  end)

  it('should constrain total duration', function()
    local generator = Generator{
      rules = {
        PitchRangeRule{min_pitch = Pitch.c4, max_pitch = Pitch.g4},
        TotalDurationRule{exact_total = 4.0},
        DurationRangeRule{min_duration = 0.5, max_duration = 2.0},
        VolumeRangeRule{min_volume = 0.5, max_volume = 1.0},
      },
      context = {
        num_notes = 4,
      },
    }

    local figure = generator:generate_one()
    expect(figure).to_not.be_nil()

    local total = 0
    for i, note in ipairs(figure.notes) do
      total = total + note.duration
    end

    -- Allow small floating point tolerance
    expect(math.abs(total - 4.0)).to.be_less_than(0.01)
  end)
end)

describe('Generated figures', function()
  local contour = require 'musica.contour'

  local function numbers(figure)
    local result = {}
    for i, note in ipairs(figure.notes) do
      result[i] = llx.tointeger(note.pitch)
    end
    return table.concat(result, ' ')
  end

  local function generate(rules, args)
    args = args or {}
    args.rules = rules
    args.context = args.context or {num_notes = 5}
    return generation.Generator(args)
  end

  it('should be audible when the rules leave everything open', function()
    local figure = generate{}:generate_one()
    expect(#figure.notes).to.be_equal_to(5)
    for _, note in ipairs(figure.notes) do
      expect(note.duration).to.be_equal_to(1)
      expect(note.volume).to.be_equal_to(0.8)
      expect(llx.tointeger(note.pitch) >= 48).to.be_truthy()
      expect(llx.tointeger(note.pitch) <= 84).to.be_truthy()
    end
  end)

  it('should repeat with the same seed and vary with others', function()
    local seen, count = {}, 0
    for seed = 1, 5 do
      local first = numbers(generate({}, {seed = seed}):generate_one())
      local second = numbers(generate({}, {seed = seed}):generate_one())
      expect(first).to.be_equal_to(second)
      if not seen[first] then seen[first], count = true, count + 1 end
    end
    expect(count).to.be_equal_to(5)
  end)

  it('should each differ from the others', function()
    local generator = generate({
      generation.PitchRangeRule{min_pitch = 60, max_pitch = 61},
      generation.TotalDurationRule{exact_total = 2},
      generation.FixedDurationRule{index = 1, duration = 1},
    }, {context = {num_notes = 2}})
    local seen, count = {}, 0
    for _, figure in generator:generate_all() do
      local line = numbers(figure)
      expect(seen[line]).to.be_nil()
      seen[line] = true
      count = count + 1
      expect((generator:validate(figure))).to.be_truthy()
    end
    expect(count).to.be_equal_to(4)
  end)

  local function lengths_for(count, total, precision)
    local figure = generate(
      {generation.TotalDurationRule{exact_total = total}},
      {context = {num_notes = count, duration_precision = precision}})
      :generate_one()
    local lengths = {}
    for i, note in ipairs(figure.notes) do
      lengths[i] = string.format('%.4g', note.duration)
    end
    table.sort(lengths)
    return table.concat(lengths, ' ')
  end

  it('should share out a total', function()
    expect(lengths_for(4, 16)).to.be_equal_to('4 4 4 4')
    expect(lengths_for(5, 1)).to.be_equal_to('0.125 0.125 0.25 0.25 0.25')
    expect(lengths_for(32, 4))
      .to.be_equal_to(('0.125 '):rep(32):sub(1, -2))
  end)

  it('should not search long for a total it cannot write', function()
    local start = os.clock()
    for _, case in ipairs{{24, 7.2}, {32, 9.6}, {32, 32 / 3}} do
      local unusual, total = 0, 0
      for length in lengths_for(case[1], case[2]):gmatch('%S+') do
        total = total + tonumber(length)
        if tonumber(length) % 0.125 ~= 0 then unusual = unusual + 1 end
      end
      expect(math.abs(total - case[2]) < 0.001).to.be_truthy()
      expect(unusual).to.be_equal_to(1)
    end
    expect(os.clock() - start < 10).to.be_truthy()
  end)

  it('should share out long totals', function()
    expect(lengths_for(3, 23)).to.be_equal_to('7 8 8')
    expect(lengths_for(5, 16)).to.be_equal_to('3 3 3 3 4')
  end)

  it('should not search long among few notes', function()
    local start = os.clock()
    expect(lengths_for(8, 7.3)).to_not.be_nil()
    expect(lengths_for(8, 8 + 1 / 3, 96)).to_not.be_nil()
    expect(lengths_for(8, 5 + 1 / 12, 12)).to_not.be_nil()
    expect(os.clock() - start < 10).to.be_truthy()
  end)

  it('should leave no note much longer than the others', function()
    for _, case in ipairs{{31, 47.123}, {16, 17.3}, {27, 41.787}} do
      for length in lengths_for(case[1], case[2]):gmatch('%S+') do
        expect(tonumber(length) <= 2).to.be_truthy()
      end
    end
  end)

  it('should not search long around an unusual length', function()
    local start = os.clock()
    for _, count in ipairs{16, 32} do
      local generator = generate({
        generation.FixedDurationRule{index = 1, duration = 0.3},
        generation.TotalDurationRule{exact_total = count / 2}},
        {context = {num_notes = count}})
      expect((generator:validate(generator:generate_one()))).to.be_truthy()
      generator = generate({
        generation.DurationRangeRule{min_duration = 1, max_duration = 1.5},
        generation.TotalDurationRule{exact_total = count + 2.25}},
        {context = {num_notes = count}})
      expect((generator:validate(generator:generate_one()))).to.be_truthy()
    end
    expect(os.clock() - start < 20).to.be_truthy()
  end)

  it('should vary pitches in a range of their own', function()
    for _, range in ipairs{{24, 47}, {86, 100}, {28, 50}} do
      local seen, count = {}, 0
      for seed = 1, 4 do
        local figure = generate({generation.PitchRangeRule{
          min_pitch = range[1], max_pitch = range[2]}}, {seed = seed})
          :generate_one()
        for _, note in ipairs(figure.notes) do
          local number = llx.tointeger(note.pitch)
          if not seen[number] then seen[number], count = true, count + 1 end
        end
      end
      expect(count >= 8).to.be_truthy()
    end
  end)

  it('should keep to the default where rules limit one end only', function()
    for _, case in ipairs{{{min_pitch=60, max_pitch=127}, 60, 84},
                          {{min_pitch=0, max_pitch=72}, 48, 72}} do
      for seed = 1, 3 do
        local figure = Generator{seed=seed, context={num_notes=4},
          rules={generation.PitchRangeRule(case[1])}}:generate_one()
        for _, note in ipairs(figure.notes) do
          local number = llx.tointeger(note.pitch)
          expect(number >= case[2] and number <= case[3]).to.be_truthy()
        end
      end
    end
  end)

  it('should not squeeze a melody between a rule and the default', function()
    for _, case in ipairs{{84, 127}, {0, 48}, {80, 127}, {60, 120}, {7, 60}} do
      local lowest, highest = 127, 0
      for seed = 1, 4 do
        local figure = Generator{seed=seed, context={num_notes=5},
          rules={generation.PitchRangeRule{
            min_pitch=case[1], max_pitch=case[2]}}}:generate_one()
        for _, note in ipairs(figure.notes) do
          local number = llx.tointeger(note.pitch)
          lowest = math.min(lowest, number)
          highest = math.max(highest, number)
        end
      end
      expect(highest - lowest > 24).to.be_truthy()
    end
  end)

  it('should make a melody of no notes', function()
    local figure = Generator{context={num_notes=0}, rules={
      generation.PitchRangeRule{min_pitch=60, max_pitch=72}}}:generate_one()
    expect(#figure.notes).to.be_equal_to(0)
  end)

  it('should refuse a seed that is no number', function()
    expect(function()
      Generator{seed=0/0, context={num_notes=2}, rules={}}:generate_one()
    end).to.throw()
  end)

  it('should keep defaults for the notes that rules leave open', function()
    local figure = generate({
      generation.FixedDurationRule{index = 2, duration = 4},
      generation.FixedVolumeRule{index = 3, volume = 0.3}}):generate_one()
    for i, note in ipairs(figure.notes) do
      expect(note.duration).to.be_equal_to(i == 2 and 4 or 1)
      expect(note.volume).to.be_equal_to(i == 3 and 0.3 or 0.8)
    end
  end)

  it('should fill a beat with triplets', function()
    local rules = {generation.TotalDurationRule{exact_total = 1}}
    for i = 1, 3 do
      rules[i + 1] =
        generation.FixedDurationRule{index = i, duration = 1 / 3}
    end
    local generator = generate(rules, {context = {num_notes = 3}})
    local figure = generator:generate_one()
    expect(figure).to_not.be_nil()
    expect((generator:validate(figure))).to.be_truthy()
  end)

  it('should have the shape of a contour', function()
    for _, shape in ipairs{
        contour.arc{from = 0, peak = 3, to = 0}, contour.turn{},
        contour.pedal{}, contour.ascend_to{to = 4}} do
      for seed = 1, 3 do
        local figure = generate({shape:to_rule()},
          {seed = seed, context = {num_notes = 4}}):generate_one()
        expect((shape:match(figure.notes))).to.be_truthy()
      end
    end
  end)

  it('should reject an unknown property to be distinct by', function()
    expect(function() generate({}, {distinct_by = {'colour'}}) end)
      .to.throw()
  end)
end)

-- Its generation example runs here, where z3 is.
require 'musica.tests.readme'

if llx.main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
