local compat = require 'llx.compat'
local unit = require 'llx.unit'
local llx = require 'llx'
local meter_module = require 'musica.meter'
local time_signature_module = require 'musica.time_signature'

local Meter = meter_module.Meter
local Pulse = meter_module.Pulse
local StressedPulse = meter_module.StressedPulse
local UnstressedPulse = meter_module.UnstressedPulse
local MeterProgression = meter_module.MeterProgression
local meter_from_time_signature = meter_module.meter_from_time_signature
local TimeSignature = time_signature_module.TimeSignature
local List = llx.List
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('PulseTest', function()
  it('should default duration to 1', function()
    expect(Pulse().duration).to.be_equal_to(1)
  end)

  it('should set custom duration', function()
    expect(Pulse(2).duration).to.be_equal_to(2)
  end)

  it('should be equal to pulse with same duration', function()
    expect(Pulse(1) == Pulse(1)).to.be_truthy()
  end)

  it('should not be equal to pulse with different '
    .. 'duration', function()
    expect(Pulse(1) == Pulse(2)).to.be_falsy()
  end)

  it('should not be equal to stressed pulse with '
    .. 'same duration', function()
    expect(Pulse(1) == StressedPulse(1)).to.be_falsy()
  end)

  it('should not be equal to unstressed pulse with '
    .. 'same duration', function()
    expect(Pulse(1) == UnstressedPulse(1)).to.be_falsy()
  end)

  it('should convert to string', function()
    expect(tostring(Pulse(1))).to.be_equal_to('Pulse(1)')
  end)
end)

describe('StressedPulseTest', function()
  it('should return true for isStressed', function()
    expect(StressedPulse():isStressed()).to.be_truthy()
  end)

  it('should be equal to stressed pulse with '
    .. 'same duration', function()
    expect(
      StressedPulse(1) == StressedPulse(1)
    ).to.be_truthy()
  end)

  it('should not be equal to stressed pulse with '
    .. 'different duration', function()
    expect(
      StressedPulse(1) == StressedPulse(2)
    ).to.be_falsy()
  end)

  it('should not be equal to unstressed pulse with '
    .. 'same duration', function()
    expect(
      StressedPulse(1) == UnstressedPulse(1)
    ).to.be_falsy()
  end)

  it('should convert to string', function()
    expect(tostring(StressedPulse(1)))
      .to.be_equal_to('StressedPulse(1)')
  end)
end)

describe('UnstressedPulseTest', function()
  it('should return false for isStressed', function()
    expect(UnstressedPulse():isStressed()).to.be_falsy()
  end)

  it('should be equal to unstressed pulse with '
    .. 'same duration', function()
    expect(
      UnstressedPulse(1) == UnstressedPulse(1)
    ).to.be_truthy()
  end)

  it('should not be equal to unstressed pulse with '
    .. 'different duration', function()
    expect(
      UnstressedPulse(1) == UnstressedPulse(2)
    ).to.be_falsy()
  end)

  it('should not be equal to stressed pulse with '
    .. 'same duration', function()
    expect(
      UnstressedPulse(1) == StressedPulse(1)
    ).to.be_falsy()
  end)

  it('should convert to string', function()
    expect(tostring(UnstressedPulse(1)))
      .to.be_equal_to('UnstressedPulse(1)')
  end)
end)

describe('MeterTest', function()
  it('should return duration of 4 for four_four', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse(),
                         StressedPulse(),
                         UnstressedPulse()})
    expect(m:duration()).to.be_equal_to(4)
  end)

  it('should return duration of 3 for waltz meter', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse(),
                         UnstressedPulse()})
    expect(m:duration()).to.be_equal_to(3)
  end)

  it('should return correct duration with '
    .. 'non-unit pulses', function()
    local m = Meter(List{StressedPulse(2),
                         UnstressedPulse(1)})
    expect(m:duration()).to.be_equal_to(3)
  end)

  it('should return number of beats unchanged', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse()})
    expect(m:beats(8)).to.be_equal_to(8)
  end)

  it('should return correct measures duration', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse(),
                         StressedPulse(),
                         UnstressedPulse()})
    expect(m:measures(3)).to.be_equal_to(12)
  end)

  it('should return length equal to number of '
    .. 'pulses', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse(),
                         StressedPulse(),
                         UnstressedPulse()})
    expect(compat.len(m)).to.be_equal_to(4)
  end)

  it('should be equal to meter with same pulses', function()
    local m1 = Meter(List{StressedPulse(),
                          UnstressedPulse()})
    local m2 = Meter(List{StressedPulse(),
                          UnstressedPulse()})
    expect(m1 == m2).to.be_truthy()
  end)

  it('should not be equal to meter with '
    .. 'different pulses', function()
    local m1 = Meter(List{StressedPulse(),
                          UnstressedPulse()})
    local m2 = Meter(List{StressedPulse(),
                          StressedPulse()})
    expect(m1 == m2).to.be_falsy()
  end)

  it('should not be equal to meter with '
    .. 'different number of pulses', function()
    local m1 = Meter(List{StressedPulse(),
                          UnstressedPulse()})
    local m2 = Meter(List{StressedPulse(),
                          UnstressedPulse(),
                          UnstressedPulse()})
    expect(m1 == m2).to.be_falsy()
  end)

  it('should convert to string', function()
    local m = Meter(List{StressedPulse(),
                         UnstressedPulse()})
    expect(tostring(m)).to.be_equal_to(
      'Meter{StressedPulse(1), UnstressedPulse(1)}')
  end)
end)

describe('MeterProgressionTest', function()
  it('should return total duration for '
    .. 'progression', function()
    local m1 = Meter(List{StressedPulse(),
                          UnstressedPulse(),
                          StressedPulse(),
                          UnstressedPulse()})
    local m2 = Meter(List{StressedPulse(),
                          UnstressedPulse(),
                          UnstressedPulse()})
    local prog = MeterProgression(
      List{{m1, 4}, {m2, 2}})
    -- 4 measures of 4/4 (16) + 2 measures of 3/4 (6) = 22
    expect(prog:duration()).to.be_equal_to(22)
  end)
end)

describe('Meter and TimeSignature', function()
  local function pulses(durations)
    local result = List{}
    for i, duration in ipairs(durations) do
      result[i] = Pulse(duration)
    end
    return Meter(result)
  end

  it('should write a meter as a time signature', function()
    local cases = {
      {{1, 1, 1, 1}, 4, 4},
      {{1, 1, 1}, 3, 4},
      {{2, 2}, 2, 2},
      {{0.5, 0.5, 0.5, 0.5, 0.5, 0.5}, 6, 8},
      {{1.5, 1.5}, 6, 8},
      {{1, 1, 1.5}, 7, 8},
      {{0.25, 0.25, 0.25}, 3, 16},
    }
    for _, case in ipairs(cases) do
      expect(pulses(case[1]):time_signature()).to.be_equal_to(
        TimeSignature{numerator=case[2], denominator=case[3]})
    end
  end)

  it('should raise for pulses no time signature can write', function()
    expect(function() pulses{1/3, 1/3}:time_signature() end).to.throw()
    expect(function() pulses{}:time_signature() end).to.throw()
  end)

  it('should make 4/4 the common meter', function()
    expect(meter_from_time_signature(time_signature_module.common_time))
      .to.be_equal_to(meter_module.common_meter)
  end)

  it('should stress every third pulse of a compound signature', function()
    local meter = meter_from_time_signature(
      TimeSignature{numerator=6, denominator=8})
    local S, U = StressedPulse(0.5), UnstressedPulse(0.5)
    expect(meter).to.be_equal_to(Meter(List{S, U, U, S, U, U}))
  end)

  it('should restore the signature a meter was made from', function()
    for _, denominator in ipairs{2, 4, 8, 16} do
      for numerator = 1, 13 do
        local signature = TimeSignature{
          numerator=numerator, denominator=denominator}
        local meter = meter_from_time_signature(signature)
        expect(meter:time_signature()).to.be_equal_to(signature)
        expect(meter:duration()).to.be_equal_to(signature:duration())
      end
    end
  end)

  it('should reach TimeSignature from the top-level module', function()
    expect(require 'musica'.TimeSignature).to.be_equal_to(TimeSignature)
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
