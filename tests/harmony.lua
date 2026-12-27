local compat = require 'llx.compat'
local unit = require 'llx.unit'
local llx = require 'llx'
local chord_module = require 'musica.chord'
local figure_module = require 'musica.figure'
local harmony = require 'musica.harmony'
local mode_module = require 'musica.mode'
local note_module = require 'musica.note'
local pitch_module = require 'musica.pitch'
local pitch_interval_module = require 'musica.pitch_interval'
local quality_module = require 'musica.quality'
local scale_module = require 'musica.scale'

local Chord = chord_module.Chord
local Figure = figure_module.Figure
local List = llx.List
local Mode = mode_module.Mode
local Note = note_module.Note
local Pitch = pitch_module.Pitch
local PitchInterval = pitch_interval_module.PitchInterval
local Quality = quality_module.Quality
local Scale = scale_module.Scale
local chord_of_numeral = harmony.chord_of_numeral
local identify_chord = harmony.identify_chord
local numeral_of_chord = harmony.numeral_of_chord
local parse_chord = chord_module.parse_chord
local parse_pitch = pitch_module.parse_pitch
local qualities = quality_module.qualities
local tointeger = llx.tointeger
local main_file = llx.main_file

-- For tovalue, which evaluates in the global environment.
_G.Chord = Chord
_G.List = List
_G.Pitch = Pitch
_G.PitchInterval = PitchInterval
_G.Quality = Quality

_ENV = unit.create_test_env(_ENV)

local c_major = Scale{tonic=Pitch.c4, mode=Mode.major}
local c_minor = Scale{tonic=Pitch.c4, mode=Mode.minor}

local function names_of(pitches)
  local names = {}
  for i, pitch in ipairs(pitches) do names[i] = pitch:name() end
  return table.concat(names, ' ')
end

describe('Pitch names', function()
  it('should be read', function()
    expect(parse_pitch('C4')).to.be_equal_to(Pitch.c4)
    expect(parse_pitch('F#3')).to.be_equal_to(Pitch.fsharp3)
    expect(parse_pitch('Bb5')).to.be_equal_to(Pitch.bflat5)
    expect(parse_pitch('bb5')).to.be_equal_to(Pitch.bflat5)
    expect(parse_pitch('B\226\153\1735')).to.be_equal_to(Pitch.bflat5)
    expect(parse_pitch('F\226\153\1753')).to.be_equal_to(Pitch.fsharp3)
    expect(tointeger(parse_pitch('Cx4'))).to.be_equal_to(62)
    expect(tointeger(parse_pitch('C-1'))).to.be_equal_to(0)
    expect(parse_pitch('A')).to.be_equal_to(Pitch.a4)
    expect(Pitch('C4')).to.be_equal_to(Pitch.c4)
  end)

  it('should raise when they are not names', function()
    for _, text in ipairs{'', 'H4', '4', 'C#x!', 'C4.5', 'C 4', 'Cm'} do
      expect(function() parse_pitch(text) end).to.throw()
    end
  end)

  it('should be read as they are written', function()
    for _, pitch in ipairs{Pitch.c4, Pitch.fsharp3, Pitch.bflat5,
        parse_pitch('Ebb2'), parse_pitch('G##-1')} do
      expect(parse_pitch(pitch:name())).to.be_equal_to(pitch)
    end
  end)
end)

describe('Chord symbols', function()
  it('should be read as they are written, for every quality', function()
    expect(#qualities > 30).to.be_truthy()
    for _, quality in ipairs(qualities) do
      for _, root in ipairs{Pitch.c4, Pitch.fsharp4, Pitch.bflat4} do
        local chord = Chord{root=root, quality=quality}
        for inversion = 0, compat.len(quality) - 1 do
          local inverted = chord:inversion(inversion)
          expect(parse_chord(inverted:symbol())).to.be_equal_to(inverted)
        end
      end
    end
  end)

  it('should name notes', function()
    local function notes(text) return names_of(parse_chord(text)
      :get_pitches()) end
    expect(notes('C')).to.be_equal_to('C4 E4 G4')
    expect(notes('Cm7')).to.be_equal_to('C4 Eb4 G4 Bb4')
    expect(notes('F#m7b5')).to.be_equal_to('F#4 A4 C5 E5')
    expect(notes('Ebmaj7')).to.be_equal_to('Eb4 G4 Bb4 D5')
    expect(notes('Bdim7')).to.be_equal_to('B4 D5 F5 Ab5')
    expect(notes('G7sus4')).to.be_equal_to('G4 C5 D5 F5')
    expect(notes('A9')).to.be_equal_to('A4 C#5 E5 G5 B5')
    expect(notes('C6/9')).to.be_equal_to('C4 E4 G4 A4 D5')
    expect(notes('C/E')).to.be_equal_to('E4 G4 C5')
    expect(notes('C/D')).to.be_equal_to('D3 C4 E4 G4')
    expect(notes('C/Bb')).to.be_equal_to('Bb3 C4 E4 G4')
    expect(names_of(parse_chord('Cm7', 2):get_pitches()))
      .to.be_equal_to('C2 Eb2 G2 Bb2')
    expect(Chord('Am')).to.be_equal_to(
      Chord{root=Pitch.a4, quality=Quality.minor})
  end)

  it('should raise when they are not names', function()
    for _, text in ipairs{'', 'H', 'Cfoo', 'C/', 'C/H', 'C/E7', 'm7'} do
      expect(function() parse_chord(text) end).to.throw()
    end
  end)

  it('should be missing for a quality without a name', function()
    local cluster = Chord{pitches=List{Pitch.c4, Pitch.dflat4, Pitch.d4}}
    expect(cluster:symbol()).to.be_nil()
  end)
end)

describe('Chord bass', function()
  local chord = Chord{root=Pitch.c4, quality=Quality.major}

  it('should leave the root and quality of an inversion', function()
    for n = -3, 5 do
      local inverted = chord:inversion(n)
      expect(inverted.root).to.be_equal_to(Pitch.c4)
      expect(inverted.quality).to.be_equal_to(Quality.major)
      expect(inverted.bass).to.be_equal_to(inverted[0])
    end
    expect(chord:inversion(1).bass).to.be_equal_to(Pitch.e4)
    expect(chord:inversion(1):inversion(1))
      .to.be_equal_to(chord:inversion(2))
    expect(chord:inversion(1) == chord).to.be_falsy()
    expect(chord < chord:inversion(1)).to.be_truthy()
  end)

  it('should leave the root and quality of a slash chord', function()
    local slash = chord / Pitch.g3
    expect(slash.root).to.be_equal_to(Pitch.c4)
    expect(slash.quality).to.be_equal_to(Quality.major)
    expect(slash.bass).to.be_equal_to(Pitch.g3)
    expect(slash:symbol()).to.be_equal_to('C/G')
  end)

  it('should allow a doubled bass', function()
    local doubled = chord / Pitch.c4
    expect(doubled:inversion(0)).to.be_equal_to(doubled)
    expect(names_of((chord / Pitch.c5):inversion(-1):get_pitches()))
      .to.be_equal_to('C4 C4 E4 G4')
  end)

  it('should need a pitch', function()
    expect(function() Chord{pitches=List{}} end).to.throw()
    expect(function() Chord{root=Pitch.c4, voicing=List{}} end).to.throw()
  end)

  it('should be the note that an inversion of a wide chord names', function()
    local ninth = Chord{root=Pitch.c4, quality=Quality.dominant_ninth}
    expect(names_of(ninth:inversion(1):get_pitches()))
      .to.be_equal_to('E4 G4 Bb4 C5 D5')
    expect(names_of(ninth:inversion(4):get_pitches()))
      .to.be_equal_to('D5 E5 G5 Bb5 C6')
  end)

  it('should be kept by a string', function()
    local inverted = chord:inversion(1)
    expect(llx.tovalue(tostring(inverted))).to.be_equal_to(inverted)
  end)
end)

describe('identify_chord', function()
  local function symbol_of(...)
    local pitches = List{}
    for i, name in ipairs{...} do pitches[i] = parse_pitch(name) end
    local chord = identify_chord(pitches)
    return chord and chord:symbol()
  end

  it('should give back a chord of every quality', function()
    for _, quality in ipairs(qualities) do
      local chord = Chord{root=Pitch.eflat4, quality=quality}
      expect(identify_chord(chord:get_pitches())).to.be_equal_to(chord)
    end
  end)

  it('should give back inversions of triads and sevenths', function()
    for _, name in ipairs{'major', 'minor', 'diminished', 'dominant_seventh',
        'major_seventh', 'minor_seventh', 'half_diminished_seventh',
        'minor_major_seventh', 'augmented', 'diminished_seventh'} do
      local chord = Chord{root=Pitch.a4, quality=Quality[name]}
      for n = 0, compat.len(chord) - 1 do
        local inverted = chord:inversion(n)
        -- A half-diminished seventh on its third is also a minor sixth.
        if not (name:find('^half') and n == 1)
            and not (name == 'minor_seventh' and n == 1) then
          expect(identify_chord(inverted:get_pitches()))
            .to.be_equal_to(inverted)
        end
      end
    end
  end)

  it('should choose between names by the bass', function()
    expect(symbol_of('C4', 'E4', 'G4', 'A4')).to.be_equal_to('C6')
    expect(symbol_of('A3', 'C4', 'E4', 'G4')).to.be_equal_to('Am7')
    expect(symbol_of('E3', 'A3', 'C4', 'G4')).to.be_equal_to('Am7/E')
    expect(symbol_of('C4', 'F4', 'G4')).to.be_equal_to('Csus4')
  end)

  it('should keep the numerals of chords that divide the octave', function()
    local scale = Scale{tonic=Pitch.c4, mode=Mode.harmonic_minor}
    for _, numeral in ipairs{'vii\194\1767', 'vii\194\17665',
        'vii\194\17643', 'vii\194\17642', 'III+', 'III+6', 'III+64'} do
      local pitches = chord_of_numeral(scale, numeral):get_pitches()
      expect(numeral_of_chord(scale, identify_chord(pitches)))
        .to.be_equal_to(numeral)
    end
  end)

  it('should accept doubled, spread and unordered notes', function()
    expect(symbol_of('G5', 'C3', 'E4', 'C5')).to.be_equal_to('C')
    expect(symbol_of('C5', 'E3', 'G4', 'E5')).to.be_equal_to('C/E')
  end)

  it('should prefer a plain name to a rare one on another note', function()
    expect(symbol_of('G3', 'B3', 'F4', 'A4', 'C5', 'E5')).to.be_equal_to('G13')
    expect(symbol_of('C4', 'E4', 'A4', 'D5')).to.be_equal_to('C6/9')
    expect(symbol_of('D4', 'F4', 'G4', 'A4')).to.be_equal_to('Dmadd11')
  end)

  it('should accept a seventh without its fifth', function()
    expect(symbol_of('G3', 'B3', 'F4')).to.be_equal_to('G7')
  end)

  it('should spell numbers by the chord', function()
    local chord = identify_chord{60, 63, 67, 70}
    expect(names_of(chord:get_pitches())).to.be_equal_to('C4 Eb4 G4 Bb4')
    expect(identify_chord{58, 62, 65}:symbol()).to.be_equal_to('Bb')
  end)

  it('should return nil when there is no name', function()
    expect(identify_chord{}).to.be_nil()
    expect(identify_chord{60}).to.be_nil()
    expect(identify_chord{60, 61, 62}).to.be_nil()
  end)
end)

describe('Roman numerals', function()
  it('should be read in major', function()
    for numeral, symbol in pairs{
        I='C', ii='Dm', V='G', V7='G7', Imaj7='Cmaj7', ii7='Dm7',
        ['vii\194\176']='Bdim', viio='Bdim', ['vii\195\1847']='Bm7b5',
        ['vii\194\1767']='Bdim7', bVII='Bb', ['III+']='Eaug',
        I6='C/E', I64='C/G', V65='G7/B', V43='G7/D', V42='G7/F',
        Iadd6='C6', V7sus4='G7sus4', ['#iv\194\176']='F#dim',
        ['V/V']='D', ['V7/ii']='A7', ['V65/V']='D7/F#',
        ['vii\194\1767/ii']='C#dim7'} do
      expect(chord_of_numeral(c_major, numeral):symbol())
        .to.be_equal_to(symbol)
    end
  end)

  it('should count the notes of the scale', function()
    expect(chord_of_numeral(c_minor, 'VII'):symbol()).to.be_equal_to('Bb')
    expect(chord_of_numeral(c_minor, '#viio'):symbol()).to.be_equal_to('Bdim')
    local harmonic = Scale{tonic=Pitch.c4, mode=Mode.harmonic_minor}
    expect(chord_of_numeral(harmonic, 'viio7'):symbol())
      .to.be_equal_to('Bdim7')
  end)

  it('should be written so that they read the same', function()
    for _, scale in ipairs{c_major, c_minor,
        Scale{tonic=Pitch.fsharp4, mode=Mode.dorian}} do
      for degree = 0, 6 do
        for _, quality in ipairs(qualities) do
          local chord = Chord{root=scale[degree], quality=quality}
          for _, shift in ipairs{-1, 0, 1} do
            local moved = chord:transpose(
              PitchInterval{number=0, accidentals=shift})
            local text = numeral_of_chord(scale, moved)
            expect(chord_of_numeral(scale, text)).to.be_equal_to(moved)
          end
        end
        for _, symbol in ipairs{'', 'm', 'dim', 'aug', '7', 'm7', 'maj7',
            'dim7', 'm7b5', 'mmaj7'} do
          local quality = quality_module.quality_of_symbol(symbol)
          for n = 1, compat.len(quality) - 1 do
            local chord =
              Chord{root=scale[degree], quality=quality}:inversion(n)
            expect(chord_of_numeral(scale, numeral_of_chord(scale, chord)))
              .to.be_equal_to(chord)
          end
        end
      end
    end
  end)

  it('should raise when they cannot be read', function()
    for _, text in ipairs{'', 'X', 'IIII', 'iV', 'V8', 'V/', 'V/X'} do
      expect(function() chord_of_numeral(c_major, text) end).to.throw()
    end
    expect(function()
      chord_of_numeral(Scale{tonic=Pitch.c4, mode=Mode.blues}, 'I')
    end).to.throw()
  end)
end)

describe('Transposition', function()
  local third = PitchInterval.minor_third

  it('should move pitches and keep the interval', function()
    expect(Pitch.c4:transpose(third)).to.be_equal_to(Pitch.eflat4)
    expect(Pitch.c4:transpose(3)).to.be_equal_to(Pitch.eflat4)
    expect(Pitch.c4:transpose(-2)).to.be_equal_to(Pitch.bflat3)
    expect(function() Pitch.c4:transpose(1.5) end).to.throw()
    for semitones = -25, 25 do
      expect(tointeger(Pitch.e4:transpose(semitones)))
        .to.be_equal_to(64 + semitones)
    end
  end)

  it('should spell a number of semitones simply', function()
    local function moved(symbol, semitones)
      return Chord(symbol):transpose(semitones):symbol()
    end
    expect(moved('Db', 1)).to.be_equal_to('D')
    expect(moved('C#', 6)).to.be_equal_to('G')
    expect(moved('Ab', 3)).to.be_equal_to('B')
    expect(moved('C', 1)).to.be_equal_to('Db')
    expect(moved('Cm', 1)).to.be_equal_to('C#m')
    local pitch = Pitch.c4
    for _ = 1, 12 do pitch = pitch:transpose(1) end
    expect(pitch).to.be_equal_to(Pitch.c5)
    for _ = 1, 12 do pitch = pitch:transpose(-1) end
    expect(pitch).to.be_equal_to(Pitch.c4)
    expect(Scale{tonic=Pitch.dflat4, mode=Mode.major}:transpose(1).tonic)
      .to.be_equal_to(Pitch.d4)
    expect(Scale{tonic=Pitch.csharp4, mode=Mode.major}:transpose(2).tonic)
      .to.be_equal_to(Pitch.eflat4)
  end)

  it('should move chords and scales', function()
    expect(Chord('C7/E'):transpose(third):symbol()).to.be_equal_to('Eb7/G')
    expect(c_major:transpose(PitchInterval.perfect_fifth))
      .to.be_equal_to(Scale{tonic=Pitch.g4, mode=Mode.major})
  end)

  it('should move notes and figures', function()
    local note = Note{pitch=Pitch.c4, time=1, duration=2, volume=0.5}
    local moved = note:transpose(third)
    expect(moved.pitch).to.be_equal_to(Pitch.eflat4)
    expect(moved).to.be_equal_to(
      Note{pitch=63, time=1, duration=2, volume=0.5})
    expect(note.pitch).to.be_equal_to(Pitch.c4)
    local figure = Figure{duration=4, notes={note, Note{pitch=60, duration=1}}}
    expect(figure:transpose(2)).to.be_equal_to(Figure{duration=4, notes={
      Note{pitch=62, time=1, duration=2, volume=0.5},
      Note{pitch=62, duration=1}}})
  end)
end)

describe('More scales', function()
  local function notes(mode)
    return names_of(Scale{tonic=Pitch.c4, mode=mode}:get_pitches())
  end

  it('should be spelled as usual', function()
    expect(notes(Mode.harmonic_minor))
      .to.be_equal_to('C4 D4 Eb4 F4 G4 Ab4 B4')
    expect(notes(Mode.melodic_minor)).to.be_equal_to('C4 D4 Eb4 F4 G4 A4 B4')
    expect(notes(Mode.major_pentatonic)).to.be_equal_to('C4 D4 E4 G4 A4')
    expect(notes(Mode.minor_pentatonic)).to.be_equal_to('C4 Eb4 F4 G4 Bb4')
    expect(notes(Mode.blues)).to.be_equal_to('C4 Eb4 F4 F#4 G4 Bb4')
    expect(notes(Mode.major_blues)).to.be_equal_to('C4 D4 Eb4 E4 G4 A4')
  end)

  it('should reach the octave', function()
    for _, name in ipairs{'harmonic_minor', 'melodic_minor', 'blues',
        'major_blues', 'major_pentatonic', 'minor_pentatonic'} do
      expect(Mode[name]:octave_interval()).to.be_equal_to(PitchInterval.octave)
    end
  end)
end)

describe('Chords of a scale', function()
  local musica = require 'musica'
  local Chord = musica.Chord
  local c_major = musica.Scale{tonic=musica.Pitch.c4, mode=musica.Mode.major}

  it('should have their names', function()
    local names = {}
    for i, chord in ipairs(musica.diatonic_chords(c_major, 4)) do
      names[i] = chord:symbol()
    end
    expect(table.concat(names, ' '))
      .to.be_equal_to('Cmaj7 Dm7 Em7 Fmaj7 G7 Am7 Bm7b5')
  end)

  it('should have tritone substitutes', function()
    expect(musica.tritone_substitute(Chord('G7')):symbol())
      .to.be_equal_to('Db7')
    for symbol, substitute in pairs{Db7='G7', Ab7='D7', Bb7='E7', F7='B7',
                                    D7='Ab7', E7='Bb7', B7='F7'} do
      expect(musica.tritone_substitute(Chord(symbol)):symbol())
        .to.be_equal_to(substitute)
    end
  end)

  it('should have names in scales without seven notes', function()
    local whole = musica.Scale{tonic=musica.Pitch.c4,
                               mode=musica.Mode.whole_tone}
    for _, chord in ipairs(musica.diatonic_chords(whole)) do
      expect(chord:symbol():sub(-3)).to.be_equal_to('aug')
    end
    -- One of seven notes keeps its own spelling: B D F# Ab, not G#.
    local hungarian = musica.Scale{tonic=musica.Pitch.c4,
                                   mode=musica.Mode.hungarian_minor}
    for _, pitch in ipairs(
        musica.diatonic_chord(hungarian, 6, 4):get_pitches()) do
      local degree = hungarian:to_pitch(hungarian:to_scale_index(pitch))
      expect(degree:name()).to.be_equal_to(pitch:name())
    end
    -- The fourth note would be the first again.
    expect(function() musica.diatonic_chord(whole, 0, 4) end).to.throw()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
