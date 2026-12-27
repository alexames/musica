local compat = require 'llx.compat'
local unit = require 'llx.unit'
local llx = require 'llx'
local direction_module = require 'musica.direction'
local mode_module = require 'musica.mode'
require 'musica.modes'
local pitch_module = require 'musica.pitch'
local quality_module = require 'musica.quality'
local scale_module = require 'musica.scale'

local Direction = direction_module.Direction
local Mode = mode_module.Mode
local Pitch = pitch_module.Pitch
local Quality = quality_module.Quality
local Scale = scale_module.Scale
local find_chord = scale_module.find_chord
local List = llx.List
local tovalue = llx.tovalue
local main_file = llx.main_file

_G.Scale = Scale
_G.Pitch = Pitch
_G.Mode = Mode
_G.List = List

_ENV = unit.create_test_env(_ENV)

describe('ScaleTest', function()
  it('should return correct pitches for major scale', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:get_pitches()).to.be_equal_to(
      List{Pitch.c4,
           Pitch.d4,
           Pitch.e4,
           Pitch.f4,
           Pitch.g4,
           Pitch.a4,
           Pitch.b4})
  end)

  it('should return b2 for index -8', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-8)).to.be_equal_to(Pitch.b2)
  end)

  it('should return c3 for index -7', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-7)).to.be_equal_to(Pitch.c3)
  end)

  it('should return d3 for index -6', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-6)).to.be_equal_to(Pitch.d3)
  end)

  it('should return e3 for index -5', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-5)).to.be_equal_to(Pitch.e3)
  end)

  it('should return f3 for index -4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-4)).to.be_equal_to(Pitch.f3)
  end)

  it('should return g3 for index -3', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-3)).to.be_equal_to(Pitch.g3)
  end)

  it('should return a3 for index -2', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-2)).to.be_equal_to(Pitch.a3)
  end)

  it('should return b3 for index -1', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(-1)).to.be_equal_to(Pitch.b3)
  end)

  it('should return c4 for index 0', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(0)).to.be_equal_to(Pitch.c4)
  end)

  it('should return d4 for index 1', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(1)).to.be_equal_to(Pitch.d4)
  end)

  it('should return e4 for index 2', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(2)).to.be_equal_to(Pitch.e4)
  end)

  it('should return f4 for index 3', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(3)).to.be_equal_to(Pitch.f4)
  end)

  it('should return g4 for index 4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(4)).to.be_equal_to(Pitch.g4)
  end)

  it('should return a4 for index 5', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(5)).to.be_equal_to(Pitch.a4)
  end)

  it('should return b4 for index 6', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(6)).to.be_equal_to(Pitch.b4)
  end)

  it('should return c5 for index 7', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(7)).to.be_equal_to(Pitch.c5)
  end)

  it('should return d5 for index 8', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitch(8)).to.be_equal_to(Pitch.d5)
  end)

  it('should return correct pitches for multiple indices', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_pitches(
      {-8, -7, -5, -3, -1, 0, 1, 3, 5, 7, 8}
    )).to.be_equal_to(
      List{Pitch.b2,
           Pitch.c3,
           Pitch.e3,
           Pitch.g3,
           Pitch.b3,
           Pitch.c4,
           Pitch.d4,
           Pitch.f4,
           Pitch.a4,
           Pitch.c5,
           Pitch.d5})
  end)

  it('should return -2 for scale index of a3', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_scale_index(Pitch.a3)).to.be_equal_to(-2)
  end)

  it('should return 0 for scale index of c4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_scale_index(Pitch.c4)).to.be_equal_to(0)
  end)

  it('should return 2 for scale index of e4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:to_scale_index(Pitch.e4)).to.be_equal_to(2)
  end)

  it('should return relative minor scale going up', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:relative{mode=Mode.minor}).to.be_equal_to(
      Scale{tonic=Pitch.a4, mode=Mode.minor})
  end)

  it('should return relative minor scale going down', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:relative{
      mode=Mode.minor, direction=Direction.down,
    }).to.be_equal_to(
      Scale{tonic=Pitch.a3, mode=Mode.minor})
  end)

  it('should return parallel minor scale', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:parallel(Mode.minor)).to.be_equal_to(
      Scale{tonic=Pitch.c4, mode=Mode.minor})
  end)

  it('should return length of 7 for major scale', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(compat.len(scale)).to.be_equal_to(7)
  end)

  it('should return b2 for index -8', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-8]).to.be_equal_to(Pitch.b2)
  end)

  it('should return c3 for index -7', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-7]).to.be_equal_to(Pitch.c3)
  end)

  it('should return d3 for index -6', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-6]).to.be_equal_to(Pitch.d3)
  end)

  it('should return e3 for index -5', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-5]).to.be_equal_to(Pitch.e3)
  end)

  it('should return f3 for index -4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-4]).to.be_equal_to(Pitch.f3)
  end)

  it('should return g3 for index -3', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-3]).to.be_equal_to(Pitch.g3)
  end)

  it('should return a3 for index -2', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-2]).to.be_equal_to(Pitch.a3)
  end)

  it('should return b3 for index -1', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[-1]).to.be_equal_to(Pitch.b3)
  end)

  it('should return c4 for index 0', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[0]).to.be_equal_to(Pitch.c4)
  end)

  it('should return d4 for index 1', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[1]).to.be_equal_to(Pitch.d4)
  end)

  it('should return e4 for index 2', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[2]).to.be_equal_to(Pitch.e4)
  end)

  it('should return f4 for index 3', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[3]).to.be_equal_to(Pitch.f4)
  end)

  it('should return g4 for index 4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[4]).to.be_equal_to(Pitch.g4)
  end)

  it('should return a4 for index 5', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[5]).to.be_equal_to(Pitch.a4)
  end)

  it('should return b4 for index 6', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[6]).to.be_equal_to(Pitch.b4)
  end)

  it('should return c5 for index 7', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[7]).to.be_equal_to(Pitch.c5)
  end)

  it('should return d5 for index 8', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[8]).to.be_equal_to(Pitch.d5)
  end)

  it('should return list of pitches for list index', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[{-3, -2, -1, 0, 1, 2}]).to.be_equal_to(
      List{Pitch.g3, Pitch.a3, Pitch.b3, Pitch.c4, Pitch.d4, Pitch.e4})
  end)

  it('should return list of pitches for another list index', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale[{-3, 0, 3}]).to.be_equal_to(
      List{Pitch.g3, Pitch.c4, Pitch.f4})
  end)

  it('should return true when scale contains c4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(Pitch.c4)).to.be_truthy()
  end)

  it('should return true when scale contains d4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(Pitch.d4)).to.be_truthy()
  end)

  it('should return true when scale contains c5', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(Pitch.c5)).to.be_truthy()
  end)

  it('should return true when scale contains a0', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(Pitch.a0)).to.be_truthy()
  end)

  it('should return true when scale contains all pitches in list', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(
      {Pitch.a0, Pitch.b1, Pitch.c2, Pitch.d3}
    )).to.be_truthy()
  end)

  it('should return false when scale does not contain csharp4', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(Pitch.csharp4)).to.be_falsy()
  end)

  it('should return false when scale does not contain '
    .. 'all pitches in list', function()
    scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(scale:contains(
      {Pitch.asharp0, Pitch.b1, Pitch.c2, Pitch.d3}
    )).to.be_falsy()
  end)

  it('should contain its own pitches whatever the tonic', function()
    for _, name in ipairs{'c4', 'g4', 'd4', 'f3', 'bflat2', 'fsharp5'} do
      for _, mode in ipairs{Mode.major, Mode.minor, Mode.locrian} do
        local scale = Scale{tonic=Pitch[name], mode=mode}
        expect(scale:contains(scale)).to.be_truthy()
      end
    end
  end)

  it('should measure membership from the tonic', function()
    local scale = Scale{tonic=Pitch.g4, mode=Mode.major}
    expect(scale:contains(Pitch.fsharp2)).to.be_truthy()
    expect(scale:contains(Pitch.gflat2)).to.be_truthy()
    expect(scale:contains(Pitch.f4)).to.be_falsy()
    expect(scale:contains(66)).to.be_truthy()
    expect(scale:contains(65)).to.be_falsy()
  end)

  it('should contain only the pitches that have a scale index', function()
    local scale = Scale{tonic=Pitch.eflat4, mode=Mode.dorian}
    for index = 0, 127 do
      expect(scale:contains(index))
        .to.be_equal_to(scale:to_scale_index(index) ~= nil)
    end
  end)

  it('should reach the octave after the last note of any mode', function()
    for _, mode in ipairs{Mode.major, Mode.whole_tone, Mode.chromatic} do
      local scale = Scale{tonic=Pitch.d4, mode=mode}
      local length = compat.len(mode)
      expect(scale[length]).to.be_equal_to(Pitch.d5)
      expect(scale[-length]).to.be_equal_to(Pitch.d3)
    end
  end)

  it('should have twelve notes in the chromatic scale', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.chromatic}
    expect(scale:get_pitches()).to.be_equal_to(
      List{Pitch.c4, Pitch.dflat4, Pitch.d4, Pitch.eflat4, Pitch.e4,
           Pitch.f4, Pitch.fsharp4, Pitch.g4, Pitch.aflat4, Pitch.a4,
           Pitch.bflat4, Pitch.b4})
    for index = 0, 127 do
      expect(scale:to_scale_index(index)).to.be_equal_to(index - 60)
    end
  end)

  it('should find an augmented triad on every whole tone', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.whole_tone}
    for n = 0, 5 do
      local chord = find_chord{
        scale=scale, quality=Quality.augmented, nth=n}
      expect(chord.root).to.be_equal_to(scale[n])
    end
  end)

  it('should spell a whole-tone scale without triple accidentals', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.whole_tone}
    expect(scale:get_pitches()).to.be_equal_to(
      List{Pitch.c4, Pitch.d4, Pitch.e4, Pitch.fsharp4,
           Pitch.aflat4, Pitch.bflat4})
  end)

  it('should name the problem when asked about a non-pitch', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    local ok, message = pcall(function() return scale:contains('c4') end)
    expect(ok).to.be_falsy()
    expect(message:find('expected a Pitch', 1, true)).to_not.be_nil()
  end)

  it('should convert scale to string and back to same scale', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.major}
    expect(tovalue(tostring(scale))).to.be_equal_to(scale)
  end)
end)

describe('FindChordTest', function()
  it('should throw when scale parameter is missing', function()
    expect(function()
      find_chord{quality=Quality.major}
    end).to.throw()
  end)

  it('should throw when quality parameter is missing', function()
    expect(function()
      find_chord{scale=Scale{tonic=Pitch.c4, mode=Mode.major}}
    end).to.throw()
  end)
end)

describe('Relative scales', function()
  local musica = require 'musica'

  it('should stay when the mode is the same', function()
    local scale = musica.Scale{tonic=musica.Pitch.c4, mode=musica.Mode.major}
    for _, direction in ipairs{1, -1} do
      expect(scale:relative{mode=musica.Mode.major, direction=direction})
        .to.be_equal_to(scale)
    end
    expect(function() scale:relative{} end).to.throw()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
