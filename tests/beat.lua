local unit = require 'llx.unit'
local llx = require 'llx'
local beat = require 'musica.beat'
local chord_module = require 'musica.chord'
local channel_module = require 'musica.channel'
local drums = require 'musica.drums'
local figure_module = require 'musica.figure'
local meter_module = require 'musica.meter'
local note_module = require 'musica.note'
local rhythm_module = require 'musica.rhythm'
local stamper_module = require 'musica.stamper'

local exact_beats = beat.exact_beats
local Figure = figure_module.Figure
local List = llx.List
local Note = note_module.Note
local Rhythm = rhythm_module.Rhythm
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('exact_beats', function()
  it('should remove what adding up gets wrong', function()
    expect(0.1 + 0.2 == 0.3).to.be_falsy()
    expect(exact_beats(0.1 + 0.2)).to.be_equal_to(0.3)
    for _, count in ipairs{3, 5, 6, 7, 9, 12, 96, 384, 480, 960} do
      local time = 0
      for i = 1, count * 20 do
        time = exact_beats(time + 1 / count)
        if time ~= i / count then error(count .. ' ' .. i) end
      end
      expect(time).to.be_equal_to(20)
    end
  end)

  it('should leave other times alone', function()
    for _, time in ipairs{0, 3, -2, 0.123456789, 1000.0001, 1e15, -0.5,
        math.huge} do
      expect(exact_beats(time)).to.be_equal_to(time)
    end
  end)
end)

describe('Exact times', function()
  local third = 1 / 3
  local tenth = 0.1

  local function repeated(value, count)
    local result = {}
    for i = 1, count do result[i] = value end
    return result
  end

  it('should end twelve triplets on the beat', function()
    local melody = {}
    for i = 1, 12 do melody[i] = {pitch=60, duration=third} end
    local figure = Figure{duration=4, melody=melody}
    for i, note in ipairs(figure.notes) do
      expect(note.time).to.be_equal_to((i - 1) / 3)
    end
    expect(figure.notes[12]:finish()).to.be_equal_to(4)
  end)

  it('should finish a note exactly', function()
    expect(Note{pitch=60, time=0.1, duration=0.2}:finish())
      .to.be_equal_to(0.3)
  end)

  it('should add up figures', function()
    local figure = Figure{duration=tenth,
                          notes={Note{pitch=60, duration=tenth}}}
    expect((figure * 30).duration).to.be_equal_to(3)
    expect((figure * 30).notes[4].time).to.be_equal_to(0.3)
    -- Figures of one length can be merged however it was reached.
    local whole = Figure{duration=0.3, notes={}}
    expect((figure * 3 + whole).duration).to.be_equal_to(0.3)
  end)

  it('should add up rhythms', function()
    local rhythm = Rhythm(repeated(tenth, 30))
    expect(rhythm:total_duration()).to.be_equal_to(3)
    expect(rhythm:augment(3).durations[1]).to.be_equal_to(0.3)
    local stamped = stamper_module.stamper{pitches=List{60}, rhythm=rhythm}
    expect(stamped.duration).to.be_equal_to(3)
    expect(stamped.notes[4].time).to.be_equal_to(0.3)
    local drummed = drums.drum_pattern{duration=3,
      layers={{pitch=36, rhythm=rhythm}}}
    expect(drummed.notes[4].time).to.be_equal_to(0.3)
  end)

  it('should add up arpeggios and instances', function()
    local arpeggio = chord_module.arpeggiate{chord=chord_module.Chord('C'),
      duration=tenth, count=4}
    expect(arpeggio.notes[4].time).to.be_equal_to(0.3)
    expect(arpeggio.duration).to.be_equal_to(0.4)
    local instance = channel_module.FigureInstance(0.2,
      Figure{duration=1, notes={Note{pitch=60, time=0.1, duration=1}}})
    for _, note in instance:time_adjusted_notes() do
      expect(note.time).to.be_equal_to(0.3)
    end
  end)

  it('should add up meters', function()
    local pulses = List{}
    for i = 1, 3 do pulses[i] = meter_module.UnstressedPulse(tenth) end
    local meter = meter_module.Meter(pulses)
    expect(meter:duration()).to.be_equal_to(0.3)
    expect(meter:measures(3)).to.be_equal_to(0.9)
    expect(meter_module.MeterProgression{{meter, 3}, {meter, 7}}:duration())
      .to.be_equal_to(3)
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
