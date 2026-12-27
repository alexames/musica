local compat = require 'llx.compat'
local unit = require 'llx.unit'
local llx = require 'llx'
local rhythm_module = require 'musica.rhythm'

local Rhythm = rhythm_module.Rhythm
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('RhythmTests', function()
  it('should create rhythm with specified durations', function()
    local rhythm = Rhythm{durations = {1, 0.5, 0.5, 1}}
    expect(#rhythm.durations).to.be_equal_to(4)
  end)

  it('should return length via __len', function()
    local rhythm = Rhythm{1, 0.5, 0.5, 1}
    expect(compat.len(rhythm)).to.be_equal_to(4)
  end)

  it('should calculate total duration correctly', function()
    local rhythm = Rhythm{1, 0.5, 0.5, 1}
    expect(rhythm:total_duration()).to.be_equal_to(3.0)
  end)

  it('should augment first duration by factor', function()
    local rhythm = Rhythm{1, 0.5}
    local augmented = rhythm:augment(2)
    expect(augmented.durations[1]).to.be_equal_to(2.0)
  end)

  it('should augment second duration by factor', function()
    local rhythm = Rhythm{1, 0.5}
    local augmented = rhythm:augment(2)
    expect(augmented.durations[2]).to.be_equal_to(1.0)
  end)

  it('should diminish first duration by factor', function()
    local rhythm = Rhythm{1, 0.5}
    local diminished = rhythm:diminish(2)
    expect(diminished.durations[1]).to.be_equal_to(0.5)
  end)

  it('should diminish second duration by factor', function()
    local rhythm = Rhythm{1, 0.5}
    local diminished = rhythm:diminish(2)
    expect(diminished.durations[2]).to.be_equal_to(0.25)
  end)

  it('should repeat pattern specified number of times', function()
    local rhythm = Rhythm{1, 0.5}
    local repeated = rhythm:repeat_pattern(3)
    expect(#repeated.durations).to.be_equal_to(6)
  end)

  it('should reverse first duration in retrograde', function()
    local rhythm = Rhythm{1, 0.5, 0.25}
    local retro = rhythm:retrograde()
    expect(retro.durations[1]).to.be_equal_to(0.25)
  end)

  it('should reverse second duration in retrograde', function()
    local rhythm = Rhythm{1, 0.5, 0.25}
    local retro = rhythm:retrograde()
    expect(retro.durations[2]).to.be_equal_to(0.5)
  end)

  it('should reverse third duration in retrograde', function()
    local rhythm = Rhythm{1, 0.5, 0.25}
    local retro = rhythm:retrograde()
    expect(retro.durations[3]).to.be_equal_to(1)
  end)
end)

describe('Rests and even rhythms', function()
  local musica = require 'musica'

  it('should leave time for rests', function()
    local rhythm = musica.Rhythm{1, -0.5, 0.5}
    expect(rhythm:total_duration()).to.be_equal_to(2)
    local figure = musica.stamper{pitches={60, 62}, rhythm=rhythm}
    expect(figure.duration).to.be_equal_to(2)
    expect(#figure.notes).to.be_equal_to(2)
    expect(figure.notes[2].time).to.be_equal_to(1.5)
    local drums = musica.drum_pattern{layers={{pitch=38, rhythm=rhythm}}}
    expect(drums.notes[2].time).to.be_equal_to(1.5)
  end)

  it('should spread notes evenly', function()
    local Rhythm = musica.Rhythm
    expect(musica.euclidean_rhythm(3, 8, 1)).to.be_equal_to(Rhythm{3, 3, 2})
    expect(musica.euclidean_rhythm(5, 8, 1))
      .to.be_equal_to(Rhythm{2, 2, 1, 2, 1})
    expect(musica.euclidean_rhythm(3, 8, 1, 1))
      .to.be_equal_to(Rhythm{-2, 3, 2, 1})
    expect(musica.euclidean_rhythm(0, 4, 1)).to.be_equal_to(Rhythm{-4})
    -- The cinquillo.
    expect(musica.euclidean_rhythm(5, 8, 1, 2))
      .to.be_equal_to(Rhythm{2, 1, 2, 1, 2})
    expect(function() musica.euclidean_rhythm(5, 4) end).to.throw()
    expect(function() musica.euclidean_rhythm(3, 8, -1) end).to.throw()
  end)

  it('should make tuplets and rotate', function()
    expect(musica.tuplet(3, 2):total_duration()).to.be_equal_to(2)
    expect(musica.Rhythm{1, 2, 3}:rotate(1))
      .to.be_equal_to(musica.Rhythm{2, 3, 1})
    expect(function() musica.Rhythm{1, 2}:rotate(0.5) end).to.throw()
    for _, args in ipairs{{2.5, 2}, {0, 2}, {3, -2}} do
      expect(function() musica.tuplet(args[1], args[2]) end).to.throw()
    end
  end)

  it('should need pitches only where one is chosen', function()
    local rhythm = musica.Rhythm{1, 1}
    expect(musica.stamper{pitches={}, rhythm=rhythm, mode='simultaneous'}
      .duration).to.be_equal_to(2)
    expect(function()
      musica.stamper{pitches={}, rhythm=rhythm}
    end).to.throw()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
