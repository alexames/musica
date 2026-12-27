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

describe('Notes for sheet music', function()
  local musica = require 'musica'
  local Articulation = musica.Articulation

  it('should keep their marks when they are copied', function()
    local note = musica.Note{pitch=60, duration=1,
      volume=musica.dynamics.mf, articulation=Articulation.staccato}
    for _, copy in ipairs{note:transpose(2), note:with{time=3},
        musica.Note(note), note:with_finish(4),
        (musica.Figure{duration=1, notes={note}} * 2).notes[2]} do
      expect(copy.articulation == Articulation.staccato).to.be_truthy()
      expect(copy.dynamic == musica.dynamics.mf).to.be_truthy()
    end
    expect(note:with{volume=0.1}.dynamic).to.be_nil()
    expect(note:with{volume=musica.dynamics.p}.dynamic == musica.dynamics.p)
      .to.be_truthy()
  end)

  it('should not have a dynamic that the volume contradicts', function()
    local p, ff = musica.dynamics.p, musica.dynamics.ff
    local note = musica.Note{pitch=60, duration=1, dynamic=p}
    expect(note.volume).to.be_equal_to(p.volume)
    expect(note:with{dynamic=ff}.volume).to.be_equal_to(ff.volume)
    expect(note:with{dynamic=false}.dynamic).to.be_nil()
    expect(note:with{volume=ff, dynamic=false}.dynamic).to.be_nil()
    expect(note:with{dynamic=false}.volume).to.be_equal_to(p.volume)
  end)

  it('should be compared by articulation last', function()
    local plain = musica.Note{pitch=60, duration=1}
    local short = plain:with{articulation=Articulation.staccato}
    expect(plain < short and plain <= short).to.be_truthy()
    expect(short < plain or short <= plain or short == plain).to.be_falsy()
    expect(short:with{articulation=false} == plain).to.be_truthy()
    expect(plain:with{articulation=Articulation.normal} == plain)
      .to.be_truthy()
  end)

  it('should refuse other marks', function()
    for _, args in ipairs{{articulation='staccato'}, {articulation=42},
                          {dynamic='mf'}, {loudness=1}} do
      expect(function()
        musica.Note{pitch=60, duration=1}:with(args)
      end).to.throw()
    end
  end)

  it('should be articulated once', function()
    local p = musica.dynamics.p
    local note = musica.Note{pitch=60, duration=1, volume=p,
                             articulation=Articulation.accent}
    local applied = musica.apply_to_note(note, Articulation.staccato)
    expect(musica.perform_note(applied).duration).to.be_equal_to(0.5)
    expect(applied.articulation).to.be_nil()
    expect(applied.dynamic == p).to.be_truthy()
    local played = musica.perform_note(note)
    expect(math.abs(played.volume - 0.48) < 1e-9).to.be_truthy()
  end)

  it('should be made from plain tables wherever they are copied', function()
    local plain = {pitch=60, time=0, duration=1, volume=0.5}
    local figure = musica.Figure{duration=1}
    figure.notes:insert(plain)
    expect(#(figure .. figure).notes).to.be_equal_to(2)
    for _, note in musica.FigureInstance(2, figure):time_adjusted_notes() do
      expect(note.time).to.be_equal_to(2)
    end
    expect(musica.apply_to_note(plain, Articulation.staccato).duration)
      .to.be_equal_to(0.5)
  end)

  it('should have the dynamics given to what makes figures', function()
    local p, f = musica.dynamics.p, musica.dynamics.f
    local stamped = musica.stamper{pitches={60, 62},
      rhythm=musica.Rhythm{1, 1}, volume={p, f}}
    expect(stamped.notes[2].dynamic == f).to.be_truthy()
    expect(musica.arpeggiate{chord=musica.Chord('C'), volume=p}
      .notes[1].dynamic == p).to.be_truthy()
  end)

  it('should sound as their articulation says', function()
    local note = musica.Note{pitch=60, duration=1, volume=0.5,
                             articulation=Articulation.staccato}
    local played = musica.perform_note(note)
    expect(played.duration).to.be_equal_to(0.5)
    expect(played.articulation).to.be_nil()
    expect(note.duration).to.be_equal_to(1)
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
