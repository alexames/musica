-- Unit tests for generation rules
-- Usage: lua tests/test_rules.lua

-- Require z3 before llx to avoid strict mode conflicts
-- with z3's global registration
local z3 = require 'z3'

local unit = require 'llx.unit'
local llx = require 'llx'

-- Load individual modules to avoid full musica import overhead
local Direction = require('musica.direction').Direction
local Figure = require('musica.figure').Figure
local Mode = require('musica.mode').Mode
local Pitch = require('musica.pitch').Pitch
local Scale = require('musica.scale').Scale

local generation = require 'musica.generation'

_ENV = unit.create_test_env(_ENV)

local InScaleRule = generation.InScaleRule
local MonotonicPitchRule = generation.MonotonicPitchRule
local AscendingPitchRule = generation.AscendingPitchRule
local DescendingPitchRule = generation.DescendingPitchRule
local StartOnPitchRule = generation.StartOnPitchRule
local EndOnPitchRule = generation.EndOnPitchRule
local OvershootRule = generation.OvershootRule
local PitchRangeRule = generation.PitchRangeRule
local MaxIntervalRule = generation.MaxIntervalRule
local ConjunctMotionRule = generation.ConjunctMotionRule
local AllOfRule = generation.AllOfRule
local AnyOfRule = generation.AnyOfRule
local NotRule = generation.NotRule

-- Helper to create a simple figure from pitches
local function make_figure(pitches)
  local melody = llx.List{}
  for i, pitch in ipairs(pitches) do
    melody:insert({pitch = pitch, duration = 1, volume = 1})
  end
  return Figure{duration = #pitches, melody = melody}
end

describe('InScaleRule', function()
  local c_major = Scale{tonic = Pitch.c4, mode = Mode.major}

  it('should validate figure in C major', function()
    local rule = InScaleRule{scale = c_major}
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.g4, Pitch.c5})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject figure with note outside scale', function()
    local rule = InScaleRule{scale = c_major}
    local figure = make_figure({Pitch.c4, Pitch.csharp4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('not in scale')
  end)

  it('should accept notes in different octaves', function()
    local rule = InScaleRule{scale = c_major}
    local figure = make_figure({Pitch.c3, Pitch.e5, Pitch.g6})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)
end)

describe('MonotonicPitchRule', function()
  it('should validate strictly ascending melody', function()
    local rule = MonotonicPitchRule{direction = Direction.up, strict = true}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject non-ascending melody in strict mode', function()
    local rule = MonotonicPitchRule{direction = Direction.up, strict = true}
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.d4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)

  it('should reject repeated notes in strict mode', function()
    local rule = MonotonicPitchRule{direction = Direction.up, strict = true}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.d4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)

  it('should allow repeated notes in non-strict mode', function()
    local rule = MonotonicPitchRule{direction = Direction.up, strict = false}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.d4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should validate strictly descending melody', function()
    local rule = MonotonicPitchRule{direction = Direction.down, strict = true}
    local figure = make_figure({Pitch.g4, Pitch.f4, Pitch.e4, Pitch.d4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)
end)

describe('AscendingPitchRule', function()
  it('should create an ascending rule', function()
    local rule = AscendingPitchRule()
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)
end)

describe('DescendingPitchRule', function()
  it('should create a descending rule', function()
    local rule = DescendingPitchRule()
    local figure = make_figure({Pitch.e4, Pitch.d4, Pitch.c4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)
end)

describe('StartOnPitchRule', function()
  it('should validate correct starting pitch', function()
    local rule = StartOnPitchRule{pitch = Pitch.c4}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject incorrect starting pitch', function()
    local rule = StartOnPitchRule{pitch = Pitch.c4}
    local figure = make_figure({Pitch.d4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('First note')
  end)

  it('should reject empty figure', function()
    local rule = StartOnPitchRule{pitch = Pitch.c4}
    local figure = Figure{duration = 0, notes = llx.List{}}

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('no notes')
  end)
end)

describe('EndOnPitchRule', function()
  it('should validate correct ending pitch', function()
    local rule = EndOnPitchRule{pitch = Pitch.g4}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject incorrect ending pitch', function()
    local rule = EndOnPitchRule{pitch = Pitch.g4}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('Last note')
  end)
end)

describe('OvershootRule', function()
  it('should validate correct overshoot pattern', function()
    local rule = OvershootRule{
      source_pitch = Pitch.c4,
      target_pitch = Pitch.g4,
      overshoot_amount = 2,
    }
    -- C4 (72) -> E4 (76) -> C5 (84, overshoot >= G4 79 + 2) -> G4 (79)
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.c5, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject pattern without sufficient overshoot', function()
    local rule = OvershootRule{
      source_pitch = Pitch.c4,
      target_pitch = Pitch.g4,
      overshoot_amount = 10,
    }
    -- C5 (84) is only 5 semitones above G4 (79), need 10
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.c5, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('overshoot')
  end)

  it('should reject wrong starting pitch', function()
    local rule = OvershootRule{
      source_pitch = Pitch.c4,
      target_pitch = Pitch.g4,
      overshoot_amount = 2,
    }
    local figure = make_figure({Pitch.d4, Pitch.e4, Pitch.a4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)

  it('should reject wrong ending pitch', function()
    local rule = OvershootRule{
      source_pitch = Pitch.c4,
      target_pitch = Pitch.g4,
      overshoot_amount = 2,
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.a4, Pitch.a4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)
end)

describe('PitchRangeRule', function()
  it('should validate pitches within range', function()
    local rule = PitchRangeRule{
      min_pitch = Pitch.c4,
      max_pitch = Pitch.c5,
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.g4, Pitch.c5})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject pitch below minimum', function()
    local rule = PitchRangeRule{
      min_pitch = Pitch.c4,
      max_pitch = Pitch.c5,
    }
    local figure = make_figure({Pitch.b3, Pitch.c4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('below minimum')
  end)

  it('should reject pitch above maximum', function()
    local rule = PitchRangeRule{
      min_pitch = Pitch.c4,
      max_pitch = Pitch.c5,
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.d5})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('above maximum')
  end)
end)

describe('MaxIntervalRule', function()
  it('should validate small intervals', function()
    local rule = MaxIntervalRule{max_semitones = 4}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject large leaps', function()
    local rule = MaxIntervalRule{max_semitones = 4}
    -- C4 to G4 is 7 semitones
    local figure = make_figure({Pitch.c4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('exceeds maximum')
  end)

  it('should handle descending intervals', function()
    local rule = MaxIntervalRule{max_semitones = 4}
    -- G4 to C4 is -7 semitones (still exceeds max)
    local figure = make_figure({Pitch.g4, Pitch.c4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)
end)

describe('ConjunctMotionRule', function()
  it('should validate stepwise motion', function()
    local rule = ConjunctMotionRule{}
    local figure = make_figure({Pitch.c4, Pitch.d4, Pitch.e4, Pitch.d4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject leaps', function()
    local rule = ConjunctMotionRule{}
    -- Major third = 4 semitones
    local figure = make_figure({Pitch.c4, Pitch.e4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('Leap')
  end)
end)

describe('AllOfRule', function()
  it('should pass when all rules pass', function()
    local rule = AllOfRule{
      rules = {
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.g4},
      }
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should fail when any rule fails', function()
    local rule = AllOfRule{
      rules = {
        StartOnPitchRule{pitch = Pitch.c4},
        EndOnPitchRule{pitch = Pitch.g4},
      }
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)
end)

describe('AnyOfRule', function()
  it('should pass when any rule passes', function()
    local rule = AnyOfRule{
      rules = {
        StartOnPitchRule{pitch = Pitch.c4},
        StartOnPitchRule{pitch = Pitch.d4},
      }
    }
    local figure = make_figure({Pitch.d4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should fail when all rules fail', function()
    local rule = AnyOfRule{
      rules = {
        StartOnPitchRule{pitch = Pitch.c4},
        StartOnPitchRule{pitch = Pitch.d4},
      }
    }
    local figure = make_figure({Pitch.e4, Pitch.f4, Pitch.g4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)
end)

describe('NotRule', function()
  it('should pass when child rule fails', function()
    local rule = NotRule{
      rule = StartOnPitchRule{pitch = Pitch.c4}
    }
    local figure = make_figure({Pitch.d4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should fail when child rule passes', function()
    local rule = NotRule{
      rule = StartOnPitchRule{pitch = Pitch.c4}
    }
    local figure = make_figure({Pitch.c4, Pitch.e4, Pitch.f4})

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
  end)
end)

-- Import duration and volume rules
local DurationRangeRule = generation.DurationRangeRule
local TotalDurationRule = generation.TotalDurationRule
local FixedDurationRule = generation.FixedDurationRule
local VolumeRangeRule = generation.VolumeRangeRule
local FixedVolumeRule = generation.FixedVolumeRule
local MonotonicVolumeRule = generation.MonotonicVolumeRule

-- Helper to create a figure with custom durations and volumes
local function make_figure_full(notes)
  local melody = llx.List{}
  for _, note in ipairs(notes) do
    melody:insert({
      pitch = note.pitch,
      duration = note.duration or 1,
      volume = note.volume or 1,
    })
  end
  local total = 0
  for _, note in ipairs(notes) do
    total = total + (note.duration or 1)
  end
  return Figure{duration = total, melody = melody}
end

describe('DurationRangeRule', function()
  it('should validate durations within range', function()
    local rule = DurationRangeRule{min_duration = 0.25, max_duration = 2.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 0.5},
      {pitch = Pitch.d4, duration = 1.0},
      {pitch = Pitch.e4, duration = 1.5},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject duration below minimum', function()
    local rule = DurationRangeRule{min_duration = 0.5, max_duration = 2.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 0.25},
      {pitch = Pitch.d4, duration = 1.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('below minimum')
  end)

  it('should reject duration above maximum', function()
    local rule = DurationRangeRule{min_duration = 0.25, max_duration = 1.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 0.5},
      {pitch = Pitch.d4, duration = 2.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('above maximum')
  end)
end)

describe('TotalDurationRule', function()
  it('should validate exact total duration', function()
    local rule = TotalDurationRule{exact_total = 3.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 1.0},
      {pitch = Pitch.d4, duration = 1.0},
      {pitch = Pitch.e4, duration = 1.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject wrong total duration', function()
    local rule = TotalDurationRule{exact_total = 4.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 1.0},
      {pitch = Pitch.d4, duration = 1.0},
      {pitch = Pitch.e4, duration = 1.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('exact')
  end)

  it('should validate total duration in range', function()
    local rule = TotalDurationRule{min_total = 2.0, max_total = 4.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 1.0},
      {pitch = Pitch.d4, duration = 1.5},
      {pitch = Pitch.e4, duration = 0.5},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)
end)

describe('FixedDurationRule', function()
  it('should validate correct fixed duration', function()
    local rule = FixedDurationRule{index = 2, duration = 0.5}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 1.0},
      {pitch = Pitch.d4, duration = 0.5},
      {pitch = Pitch.e4, duration = 1.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject wrong fixed duration', function()
    local rule = FixedDurationRule{index = 2, duration = 0.5}
    local figure = make_figure_full({
      {pitch = Pitch.c4, duration = 1.0},
      {pitch = Pitch.d4, duration = 1.0},
      {pitch = Pitch.e4, duration = 1.0},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('required')
  end)
end)

describe('VolumeRangeRule', function()
  it('should validate volumes within range', function()
    local rule = VolumeRangeRule{min_volume = 0.3, max_volume = 0.9}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.7},
      {pitch = Pitch.e4, volume = 0.8},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject volume below minimum', function()
    local rule = VolumeRangeRule{min_volume = 0.5, max_volume = 1.0}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.3},
      {pitch = Pitch.d4, volume = 0.7},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('below minimum')
  end)

  it('should reject volume above maximum', function()
    local rule = VolumeRangeRule{min_volume = 0.0, max_volume = 0.8}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.95},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('above maximum')
  end)
end)

describe('FixedVolumeRule', function()
  it('should validate correct fixed volume', function()
    local rule = FixedVolumeRule{index = 1, volume = 0.8}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.8},
      {pitch = Pitch.d4, volume = 0.5},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject wrong fixed volume', function()
    local rule = FixedVolumeRule{index = 1, volume = 0.8}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.5},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('required')
  end)
end)

describe('MonotonicVolumeRule', function()
  it('should validate increasing volume (crescendo)', function()
    local rule = MonotonicVolumeRule{increasing = true}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.3},
      {pitch = Pitch.d4, volume = 0.5},
      {pitch = Pitch.e4, volume = 0.8},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should validate decreasing volume (decrescendo)', function()
    local rule = MonotonicVolumeRule{increasing = false}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.9},
      {pitch = Pitch.d4, volume = 0.6},
      {pitch = Pitch.e4, volume = 0.3},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject non-monotonic volume for crescendo', function()
    local rule = MonotonicVolumeRule{increasing = true}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.8},
      {pitch = Pitch.e4, volume = 0.4},  -- decreases
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('less than')
  end)

  it('should allow equal volumes in non-strict mode', function()
    local rule = MonotonicVolumeRule{increasing = true, strict = false}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.5},
      {pitch = Pitch.e4, volume = 0.8},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_truthy()
  end)

  it('should reject equal volumes in strict mode', function()
    local rule = MonotonicVolumeRule{increasing = true, strict = true}
    local figure = make_figure_full({
      {pitch = Pitch.c4, volume = 0.5},
      {pitch = Pitch.d4, volume = 0.5},
      {pitch = Pitch.e4, volume = 0.8},
    })

    local ok, err = rule:validate(figure)
    expect(ok).to.be_falsy()
    expect(err).to.contain('not strictly greater')
  end)
end)

describe('Every rule', function()
  local P = Pitch
  local contour = require 'musica.contour'
  local d_major = Scale{tonic = P.d4, mode = Mode.major}
  local C, D = P.c4, P.d4
  local Up, Down = Direction.up, Direction.down

  -- A few pitches, durations and volumes, so that figures often come close to
  -- the edge of a rule.
  local pitches = {58, 60, 61, 62, 62, 64, 66, 67}
  local durations = {0.25, 0.333, 0.5, 1, 0.249, 0.501, 0.5}
  local volumes = {0.2, 0.5, 0.667, 0.8, 0.499, 0.501, 0.5}

  local function rising() return AscendingPitchRule{} end
  local rules = {
    InScaleRule{scale = d_major},
    StartOnPitchRule{pitch = C},
    EndOnPitchRule{pitch = D},
    PitchRangeRule{min_pitch = C, max_pitch = P.e4},
    MaxIntervalRule{max_semitones = 3},
    ConjunctMotionRule{},
    AscendingPitchRule{},
    DescendingPitchRule{strict = false},
    OvershootRule{source_pitch = C, target_pitch = D},
    OvershootRule{source_pitch = C, target_pitch = D, peak_position = 3},
    OvershootRule{source_pitch = C, target_pitch = D, peak_position = 1},
    OvershootRule{source_pitch = 66, target_pitch = 60, overshoot_amount = 2},
    OvershootRule{source_pitch = C, target_pitch = D, overshoot_amount = 0},
    generation.DurationRangeRule{min_duration = 1 / 3, max_duration = 0.5},
    generation.TotalDurationRule{exact_total = 1},
    generation.TotalDurationRule{min_total = 2 / 3, max_total = 2},
    generation.FixedDurationRule{index = 3, duration = 1 / 3},
    generation.VolumeRangeRule{min_volume = 0.5, max_volume = 2 / 3},
    generation.FixedVolumeRule{index = 2, volume = 2 / 3},
    generation.MonotonicVolumeRule{increasing = true},
    generation.MonotonicVolumeRule{increasing = false, strict = true},
    AllOfRule{},
    AllOfRule{rules = {rising()}},
    AllOfRule{rules = {rising(), InScaleRule{scale = d_major}}},
    AnyOfRule{},
    AnyOfRule{rules = {rising()}},
    AnyOfRule{rules = {rising(), StartOnPitchRule{pitch = C}}},
    AnyOfRule{rules = {rising(), AllOfRule{}}},
    AnyOfRule{rules = {AscendingPitchRule{enabled = false}}},
    NotRule{rule = rising()},
    NotRule{rule = AllOfRule{}},
    NotRule{rule = AnyOfRule{}},
    NotRule{rule = AscendingPitchRule{enabled = false}},
    NotRule{rule = generation.FixedVolumeRule{index = 3, volume = 0.5}},
    NotRule{rule = generation.VolumeRangeRule{
      min_volume = 0.5, max_volume = 1}},
    NotRule{rule = generation.DurationRangeRule{
      min_duration = 0.25, max_duration = 0.5}},
    NotRule{rule = generation.FixedDurationRule{index = 1, duration = 0.5}},
    NotRule{rule = generation.TotalDurationRule{exact_total = 1}},
    NotRule{rule = generation.TotalDurationRule{min_total = 1}},
    generation.DurationRangeRule{min_duration = 0.5},
    generation.VolumeRangeRule{max_volume = 0.5},
    contour.ascend_to{to = 4}:to_rule(),
    contour.descend_to{to = 0}:to_rule{anchor = 4},
    contour.stepwise_walk{direction = Up}:to_rule{scale = d_major},
    contour.stepwise_walk{direction = Down}:to_rule{scale = d_major},
    contour.arc{from = 0, peak = 4, to = 0}:to_rule(),
    contour.arc{from = 4, peak = 0, to = 4}:to_rule(),
    contour.pedal{}:to_rule(),
    contour.neighbor_turn{}:to_rule(),
    contour.neighbor_turn{center = 0, neighbor = -1}:to_rule(),
    contour.double_neighbor{}:to_rule(),
    contour.turn{}:to_rule(),
    contour.zigzag{}:to_rule(),
    contour.leap_then_hold{}:to_rule{anchor = 4, target = 0},
    contour.free_scale_indices{indices = llx.List{0, 2, 0}}:to_rule(),
    contour.chromatic_glide{direction = Up}:to_rule(),
    contour.chromatic_glide{}:to_rule(),
    (contour.ascend_to{to = 2} .. contour.pedal{}):to_rule{
      {length = 2}, {length = 2}},
  }
  local musica = require 'musica'
  local chords = musica.Progression{chords = 'C D7 Am', durations = 2 / 3}
  local against = Figure{melody = {{pitch = 62, duration = 0.5},
    {pitch = 64, duration = 1 / 3}, {pitch = 59, duration = 0.5}}}
  for _, rule in ipairs{
      generation.ChordToneRule{progression = chords},
      generation.ChordToneRule{progression = chords, every = 1 / 3},
      generation.ChordToneRule{progression = chords, every = 0.5},
      generation.CounterpointRule{against = against},
      generation.CounterpointRule{against = make_figure({60, 67, 65})},
      generation.CounterpointRule{against = make_figure({48, 50, 52, 53})},
      generation.ForbiddenIntervalsRule{intervals = {2, 4}},
      generation.LeapRecoveryRule{leap = 2, step = 2},
      generation.MaxRepeatsRule{},
      generation.MaxRepeatsRule{count = 2},
      generation.SingleClimaxRule{},
      generation.SingleClimaxRule{index = 2},
      generation.RhythmRule{rhythm = musica.Rhythm{0.5, 0.25}},
      generation.AllowedDurationsRule{durations = {0.5, 1 / 3, 1}}} do
    table.insert(rules, rule)
    table.insert(rules, NotRule{rule = rule})
    table.insert(rules, AnyOfRule{rules = {rule, rising()}})
  end

  local state = 3
  local function pick(choices)
    state = state * 48271 % 2147483647
    return choices[state % #choices + 1]
  end

  local figures = {}
  for i = 0, 119 do
    local melody = {}
    for j = 1, i % 6 do
      melody[j] = {pitch = pick(pitches), duration = pick(durations),
                   volume = pick(volumes)}
    end
    figures[i + 1] = Figure{duration = 0, melody = melody}
  end
  -- Shapes that chance seldom makes.
  for _, line in ipairs{
      {60, 62, 64, 66}, {66, 64, 62, 61}, {60, 61, 62, 63}, {63, 62, 61, 60},
      {60, 64, 64, 62}, {60, 64, 62}, {60, 60, 64, 62}, {60, 64, 62, 64, 62},
      {60, 66, 62, 64, 62}, {66, 66, 60}, {66, 67, 60}, {60, 62, 62},
      {62, 60, 62}, {60, 62, 60}, {60, 62, 58, 60}, {62, 60, 58, 60},
      {60, 60, 60}, {67, 60, 60}, {60, 62, 60, 62}, {60, 67, 67, 67},
      {60, 62, 62, 62}, {60, 64, 64}} do
    table.insert(figures, make_figure(line))
  end

  local function pin(ctx, figure)
    for i, note in ipairs(figure.notes) do
      ctx:add_constraint(ctx:pitch_at(i):eq(ctx:pitch_to_z3(note.pitch)))
      ctx:add_constraint(
        ctx:duration_at(i):eq(ctx:duration_to_z3(note.duration)))
      ctx:add_constraint(ctx:volume_at(i):eq(ctx:volume_to_z3(note.volume)))
    end
  end

  -- Returns a function that tells whether a figure satisfies the constraint a
  -- rule gives to Z3. It has a context for each number of notes: Lua does not
  -- know how much memory one takes, so making many can use all there is.
  local function constraint_of(rule)
    local contexts = {}
    return function(figure)
      local count = #figure.notes
      local ctx = contexts[count]
      if not ctx then
        ctx = generation.GenerationContext{num_notes = count}
        contexts[count] = ctx
        local constraint = rule:to_z3(ctx)
        if constraint then ctx:add_constraint(constraint) end
      end
      ctx:get_solver():push()
      pin(ctx, figure)
      local result = ctx:get_solver():check()
      ctx:get_solver():pop()
      return result == 'sat'
    end
  end

  for index, rule in ipairs(rules) do
    it('should validate what it generates, and only that: '
      .. index .. ' ' .. rule.name, function()
      local allows = constraint_of(rule)
      for _, figure in ipairs(figures) do
        local ok, message = rule:validate(figure)
        if ok ~= allows(figure) then
          local line = {}
          for i, note in ipairs(figure.notes) do
            line[i] = string.format('%s:%s:%s', llx.tointeger(note.pitch),
              note.duration, note.volume)
          end
          error(string.format('%s: validate gives %s (%s) for %s',
            tostring(rule), tostring(ok), tostring(message),
            table.concat(line, ' ')))
        end
      end
    end)
  end

  it('should be left out when it is not enabled', function()
    for _, class in ipairs{
        InScaleRule, StartOnPitchRule, EndOnPitchRule, MaxIntervalRule,
        ConjunctMotionRule, AscendingPitchRule, OvershootRule,
        generation.DurationRangeRule, generation.TotalDurationRule,
        generation.FixedDurationRule, generation.VolumeRangeRule,
        generation.FixedVolumeRule, generation.MonotonicVolumeRule,
        AllOfRule, AnyOfRule, NotRule, generation.ContourRule} do
      expect(class{enabled = false}.enabled).to.be_falsy()
      expect(class{}.enabled).to.be_truthy()
    end
    expect(PitchRangeRule{min_pitch = C, max_pitch = D, enabled = false}
      .enabled).to.be_falsy()
  end)

  it('should raise when the precision cannot express a value', function()
    local ctx = generation.GenerationContext{
      num_notes = 1, duration_precision = 4}
    local fixed = generation.FixedDurationRule{index = 1, duration = 0.3}
    expect(function() fixed:to_z3(ctx) end).to.throw()
  end)
end)

describe('Rules for harmony and melody', function()
  local musica = require 'musica'
  local G = generation
  local against = make_figure({Pitch.c4, Pitch.d4, Pitch.f4, Pitch.e4})
  local chords = musica.Progression{chords='C G7/F', durations=2}

  -- Each: the rule, melodies that keep to it, and melodies that do not.
  local cases = {
    {G.ChordToneRule{progression=chords},
     {{60, 64, 65, 71}, {67, 72, 67, 62}},
     {{60, 62, 65, 71}, {60, 64, 64, 65}}},
    {G.ChordToneRule{progression=chords, every=2},
     {{60, 62, 65, 72}, {67, 61, 71, 61}},
     {{62, 64, 65, 71}, {60, 62, 64, 65}}},
    {G.CounterpointRule{against=against},
     {{67, 65, 69, 67}, {60, 65, 62, 64}},
     {{67, 69, 69, 67}, {72, 74, 69, 67}, {61, 65, 69, 67},
      -- To the next octave, or the other way.
      {67, 81, 69, 67}, {72, 62, 69, 67}, {79, 69, 69, 67}}},
    {G.CounterpointRule{against=against, allow_parallels=true},
     {{67, 69, 69, 67}}, {{66, 68, 69, 67}}},
    {G.CounterpointRule{against=against, position='above'},
     {{67, 65, 69, 67}}, {{60, 65, 62, 64}}},
    {G.CounterpointRule{against=against, position='below'},
     {{60, 59, 62, 60}}, {{67, 65, 69, 67}}},
    {G.ForbiddenIntervalsRule{},
     {{60, 67, 59, 64}},
     {{60, 66, 67, 68}, {60, 62, 73, 72}, {70, 60, 62, 64}}},
    {G.ForbiddenIntervalsRule{intervals={musica.PitchInterval('m3')}},
     {{60, 64, 62, 60}}, {{60, 63, 62, 60}, {63, 60, 62, 64}}},
    {G.LeapRecoveryRule{},
     {{60, 67, 65, 64}, {67, 60, 62, 69}},
     {{60, 67, 69, 71}, {67, 60, 59, 60}, {60, 67, 67, 65}, {60, 67, 64, 62}}},
    {G.MaxRepeatsRule{}, {{60, 62, 60, 62}}, {{60, 60, 62, 64}}},
    {G.MaxRepeatsRule{count=2}, {{60, 60, 62, 62}}, {{60, 62, 62, 62}}},
    {G.SingleClimaxRule{}, {{60, 67, 60, 60}}, {{60, 67, 64, 67}}},
    {G.SingleClimaxRule{index=2}, {{60, 67, 64, 65}}, {{67, 60, 64, 65}}},
  }

  -- What Z3 says of a melody, given as pitches and durations.
  local function allows(rule, pitches, durations)
    local context = G.GenerationContext{num_notes=#pitches}
    local constraint = rule:to_z3(context)
    if constraint then context:add_constraint(constraint) end
    local fixed = llx.List{}
    for i, pitch in ipairs(pitches) do
      fixed:insert(context:pitch_at(i):eq(context:int_val(pitch)))
      fixed:insert(context:duration_at(i):eq(context:int_val(
        durations[i] * context:get_duration_precision())))
    end
    return context:allows(context:all(fixed))
  end

  it('should agree on what they accept, by hand and in Z3', function()
    for i, case in ipairs(cases) do
      for column = 2, 3 do
        for j, pitches in ipairs(case[column]) do
          local wanted = column == 2
          local where = ('case %d, %s melody %d'):format(
            i, wanted and 'good' or 'bad', j)
          if (case[1]:validate(make_figure(pitches))) ~= wanted then
            error('validate: ' .. where)
          end
          if allows(case[1], pitches, {1, 1, 1, 1}) ~= wanted then
            error('to_z3: ' .. where)
          end
        end
      end
    end
  end)

  it('should limit durations', function()
    local rhythm = G.RhythmRule{rhythm=musica.Rhythm{1, 0.5}}
    local allowed = G.AllowedDurationsRule{durations={1, 0.5}}
    for _, case in ipairs{{rhythm, {1, 0.5}, true}, {rhythm, {0.5, 1}, false},
                          {rhythm, {1}, false}, {allowed, {0.5, 1}, true},
                          {allowed, {0.5, 0.75}, false}} do
      local rule, durations, wanted = case[1], case[2], case[3]
      local melody, pitches = {}, {}
      for i, duration in ipairs(durations) do
        melody[i], pitches[i] = {pitch=60, duration=duration}, 60
      end
      expect((rule:validate(Figure{melody=melody}))).to.be_equal_to(wanted)
      expect(allows(rule, pitches, durations)).to.be_equal_to(wanted)
    end
  end)

  it('should know the chord after triplets', function()
    local third = 1 / 3
    local rhythm = musica.Rhythm{third, third, third, third, third, third, 2}
    for _, every in ipairs{0, 1} do
      local figure = G.Generator{seed=1, context={num_notes=7}, rules={
        G.RhythmRule{rhythm=rhythm},
        G.ChordToneRule{progression=musica.Progression{chords='C G',
          durations=2}, every=every > 0 and every or nil},
        G.TotalDurationRule{exact_total=4}}}:generate_one()
      expect(figure).to_not.be_nil()
      local class = llx.tointeger(figure.notes[7].pitch) % 12
      expect(class == 7 or class == 11 or class == 2).to.be_truthy()
    end
  end)

  it('should fill a total with triplets', function()
    -- This once made Z3 fail with an overflow.
    for _, precision in ipairs{1000, 960} do
      local allowed = G.AllowedDurationsRule{durations={1 / 3, 2 / 3, 1}}
      local rules = {AllOfRule{rules={allowed}},
                     G.TotalDurationRule{exact_total=4}}
      local figure = G.Generator{seed=1, rules=rules,
        context={num_notes=8, duration_precision=precision}}:generate_one()
      expect(figure).to_not.be_nil()
      for _, rule in ipairs(rules) do
        expect((rule:validate(figure))).to.be_truthy()
      end
    end
  end)

  it('should choose a triplet length for each note', function()
    -- Z3 before 4.16 could corrupt memory here on Windows.
    local rules = {G.TotalDurationRule{exact_total=4}}
    for i = 1, 8 do
      local options = {}
      for j, duration in ipairs{1 / 3, 2 / 3, 1} do
        options[j] = G.FixedDurationRule{index=i, duration=duration}
      end
      table.insert(rules, AnyOfRule{rules=options})
    end
    local figure = G.Generator{context={num_notes=8}, rules=rules}
      :generate_one()
    expect(figure).to_not.be_nil()
    for _, rule in ipairs(rules) do
      expect((rule:validate(figure))).to.be_truthy()
    end
  end)

  it('should accept a long line of rounded triplets', function()
    local melody, thirds, others = {}, {}, {}
    for i = 1, 120 do
      melody[i] = {pitch=67, duration=0.333}
      others[i] = {pitch=60, duration=1 / 3}
      thirds[i] = 1 / 3
    end
    local figure = Figure{melody=melody}
    expect((G.RhythmRule{rhythm=musica.Rhythm(thirds)}:validate(figure)))
      .to.be_truthy()
    expect((G.CounterpointRule{against=Figure{melody=others}}
      :validate(figure))).to.be_truthy()
  end)

  it('should not mistake a long melody for a longer one', function()
    local melody = {}
    for i = 1, 300 do melody[i] = {pitch=60, duration=0.125} end
    local figure = Figure{melody=melody}
    expect((G.TotalDurationRule{exact_total=37.5}:validate(figure)))
      .to.be_truthy()
    expect((G.TotalDurationRule{exact_total=37.625}:validate(figure)))
      .to.be_falsy()
  end)

  it('should have exact durations where the precision has them', function()
    for _, rule in ipairs{
        G.RhythmRule{rhythm=musica.Rhythm{1 / 3, 1 / 3}},
        G.AllowedDurationsRule{durations={1 / 3}},
        G.FixedDurationRule{index=2, duration=1 / 3}} do
      local figure = G.Generator{rules={rule},
        context={num_notes=2, duration_precision=3000}}:generate_one()
      expect(math.abs(figure.notes[2].duration - 1 / 3) < 1e-9)
        .to.be_truthy()
    end
  end)

  it('should see notes that do not follow one another', function()
    local figure = Figure{duration=10, notes={
      musica.Note{pitch=67, time=0, duration=1},
      musica.Note{pitch=65, time=5, duration=1}}}
    expect((G.RhythmRule{rhythm=musica.Rhythm{1, 1}}:validate(figure)))
      .to.be_falsy()
    expect((G.CounterpointRule{against=make_figure({60, 62})}
      :validate(figure))).to.be_falsy()
  end)

  it('should be solved together, in a range that can be sung', function()
    for seed = 1, 3 do
      local rules = {
        InScaleRule{scale=Scale{tonic=Pitch.c4, mode=Mode.major}},
        G.CounterpointRule{against=against, position='above'},
        G.LeapRecoveryRule{}, G.MaxRepeatsRule{}, G.SingleClimaxRule{}}
      local figure = G.Generator{seed=seed, context={num_notes=4}, rules=rules}
        :generate_one()
      expect(figure).to_not.be_nil()
      for _, rule in ipairs(rules) do
        expect((rule:validate(figure))).to.be_truthy()
      end
      for _, note in ipairs(figure.notes) do
        expect(llx.tointeger(note.pitch) <= 84).to.be_truthy()
      end
    end
  end)

  it('should refuse what they cannot use', function()
    expect(function() G.ChordToneRule{} end).to.throw()
    expect(function() G.CounterpointRule{} end).to.throw()
    expect(function() G.CounterpointRule{against=against, position='on'} end)
      .to.throw()
    expect(function() G.RhythmRule{rhythm=musica.Rhythm{1, -1}} end).to.throw()
    expect(function() G.MaxRepeatsRule{count=0} end).to.throw()
    expect(function() G.LeapRecoveryRule{leap=0} end).to.throw()
    expect(function() G.LeapRecoveryRule{step=1.5} end).to.throw()
    expect(function() G.SingleClimaxRule{index=1.5} end).to.throw()
    expect(function() G.AllowedDurationsRule{} end).to.throw()
    expect(function() G.AllowedDurationsRule{durations={0}} end).to.throw()
    expect(function() G.ForbiddenIntervalsRule{intervals={6.5}} end).to.throw()
    expect(function()
      G.CounterpointRule{against=against, consonances={3.5}}
    end).to.throw()
  end)
end)

if llx.main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
