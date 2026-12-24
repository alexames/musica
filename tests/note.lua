local unit = require 'llx.unit'
local llx = require 'llx'
local note_module = require 'musica.note'
local pitch_module = require 'musica.pitch'

local Note = note_module.Note
local Pitch = pitch_module.Pitch
local tovalue = llx.tovalue
local main_file = llx.main_file

_G.Note = Note
_G.Pitch = Pitch

_ENV = unit.create_test_env(_ENV)

describe('NoteTest', function()
  it('should set pitch when initialized with volume', function()
    local note = Note{pitch=72, time=0, duration=2, volume=1}
    expect(note.pitch).to.be_equal_to(72)
  end)

  it('should set time when initialized with volume', function()
    local note = Note{pitch=72, time=0, duration=2, volume=1}
    expect(note.time).to.be_equal_to(0)
  end)

  it('should set duration when initialized with volume', function()
    local note = Note{pitch=72, time=0, duration=2, volume=1}
    expect(note.duration).to.be_equal_to(2)
  end)

  it('should set volume when initialized with volume', function()
    local note = Note{pitch=72, time=0, duration=2, volume=1}
    expect(note.volume).to.be_equal_to(1)
  end)

  it('should set pitch when initialized without volume', function()
    local note = Note{pitch=72, time=0, duration=2}
    expect(note.pitch).to.be_equal_to(72)
  end)

  it('should set time when initialized without volume', function()
    local note = Note{pitch=72, time=0, duration=2}
    expect(note.time).to.be_equal_to(0)
  end)

  it('should set duration when initialized without volume', function()
    local note = Note{pitch=72, time=0, duration=2}
    expect(note.duration).to.be_equal_to(2)
  end)

  it('should default volume to 1 when initialized without volume', function()
    local note = Note{pitch=72, time=0, duration=2}
    expect(note.volume).to.be_equal_to(1)
  end)

  it('should throw error when pitch is missing', function()
    expect(function() Note{time=0, duration=2} end).to.throw()
  end)

  it('should default time to 0 when time is missing', function()
    local note = Note{pitch=72, duration=2}
    expect(note.time).to.be_equal_to(0)
  end)

  it('should throw error when duration is missing', function()
    expect(function() Note{pitch=72, time=0} end).to.throw()
  end)

  it('should return new note with correct finish via with_finish', function()
    local note = Note{pitch=72, time=10, duration=15}
    local adjusted = note:with_finish(12)
    expect(adjusted:finish()).to.be_equal_to(12)
    expect(adjusted.time).to.be_equal_to(10)
    expect(adjusted.duration).to.be_equal_to(2)
  end)

  it('with_finish should not mutate original note', function()
    local note = Note{pitch=72, time=10, duration=15}
    note:with_finish(12)
    expect(note.duration).to.be_equal_to(15)
  end)

  it('should calculate finish time correctly', function()
    local note = Note{pitch=72, time=10, duration=2}
    expect(note:finish()).to.be_equal_to(12)
  end)

  it('should order by duration when time and pitch match', function()
    local a = Note{pitch=72, time=0, duration=1, volume=1}
    local b = Note{pitch=72, time=0, duration=2, volume=1}
    expect(a < b).to.be_truthy()
  end)

  it('should order by volume when time pitch and duration match', function()
    local a = Note{pitch=72, time=0, duration=2, volume=0.5}
    local b = Note{pitch=72, time=0, duration=2, volume=1.0}
    expect(a < b).to.be_truthy()
  end)

  it('should not be less than when all fields equal', function()
    local a = Note{pitch=72, time=0, duration=2, volume=1}
    local b = Note{pitch=72, time=0, duration=2, volume=1}
    expect(a < b).to.be_falsy()
  end)

  it('should convert note to string and back to same note', function()
    local note = Note{pitch=72, time=0, duration=2}
    expect(tovalue(tostring(note))).to.be_equal_to(note)
  end)

  it('should keep the spelling of its pitch', function()
    local note = Note{pitch=Pitch.dflat4, duration=1}
    expect(note.pitch).to.be_equal_to(Pitch.dflat4)
    expect(note:with_finish(3).pitch).to.be_equal_to(Pitch.dflat4)
    expect(tovalue(tostring(note)).pitch).to.be_equal_to(Pitch.dflat4)
  end)

  it('should compare by sound, not by spelling', function()
    local flat = Note{pitch=Pitch.dflat4, duration=1}
    local sharp = Note{pitch=Pitch.csharp4, duration=1}
    local number = Note{pitch=61, duration=1}
    expect(flat == sharp).to.be_truthy()
    expect(flat == number).to.be_truthy()
    expect(flat < Note{pitch=62, duration=1}).to.be_truthy()
    expect(number < Note{pitch=Pitch.d4, duration=1}).to.be_truthy()
    expect(number < flat).to.be_falsy()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
