local unit = require 'llx.unit'
local llx = require 'llx'
local key_signature = require 'musica.key_signature'
local mode_module = require 'musica.mode'
local pitch_module = require 'musica.pitch'
local scale_module = require 'musica.scale'

local Mode = mode_module.Mode
local Pitch = pitch_module.Pitch
local Scale = scale_module.Scale
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('Key signatures', function()
  it('should count the sharps of a scale', function()
    local cases = {
      {Pitch.c4, Mode.major, 0, 'major'},
      {Pitch.fsharp4, Mode.major, 6, 'major'},
      {Pitch.eflat4, Mode.major, -3, 'major'},
      {Pitch.a4, Mode.minor, 0, 'minor'},
      {Pitch.c4, Mode.minor, -3, 'minor'},
      {Pitch.d4, Mode.dorian, 0, 'dorian'},
      {Pitch.e4, Mode.phrygian, 0, 'phrygian'},
      {Pitch.f4, Mode.lydian, 0, 'lydian'},
      {Pitch.g4, Mode.mixolydian, 0, 'mixolydian'},
      {Pitch.b4, Mode.locrian, 0, 'locrian'},
    }
    for _, case in ipairs(cases) do
      local sharps, name = key_signature.key_signature_of(
        Scale{tonic=case[1], mode=case[2]})
      expect(sharps).to.be_equal_to(case[3])
      expect(name).to.be_equal_to(case[4])
    end
  end)

  it('should match the accidentals in the scale', function()
    for sharps = -7, 7 do
      for _, is_minor in ipairs{false, true} do
        local scale = key_signature.scale_of_key_signature(sharps, is_minor)
        local count = 0
        for i = 0, 6 do count = count + scale[i].accidentals end
        expect(count).to.be_equal_to(sharps)
        expect(scale.tonic.octave).to.be_equal_to(4)
        expect((key_signature.key_signature_of(scale)))
          .to.be_equal_to(sharps)
      end
    end
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
