local unit = require 'llx.unit'
local llx = require 'llx'
local musica = require 'musica'
local Chord = musica.Chord
local Progression = musica.Progression
local main_file = llx.main_file
local Pitch = musica.Pitch
local Mode = musica.Mode
local Scale = musica.Scale

_ENV = unit.create_test_env(_ENV)

local c_major = Scale{tonic=Pitch.c4, mode=Mode.major}
local tointeger = llx.tointeger

local function symbols(progression)
  local result = {}
  for i, chord in ipairs(progression.chords) do result[i] = chord:symbol() end
  return table.concat(result, ' ')
end

local function numbers(chord)
  local result = {}
  for i, pitch in ipairs(chord:get_pitches()) do result[i] = pitch:name() end
  return table.concat(result, ' ')
end

describe('Progression', function()
  it('should read numerals and chord symbols', function()
    local progression = Progression{scale=c_major, numerals='ii7 V7 | Imaj7'}
    expect(symbols(progression)).to.be_equal_to('Dm7 G7 Cmaj7')
    expect(progression == Progression{chords='Dm7 G7 Cmaj7'}).to.be_truthy()
    expect(table.concat(progression:numerals(), ' '))
      .to.be_equal_to('ii7 V7 Imaj7')
  end)

  it('should know when each chord sounds', function()
    local progression = Progression{chords='C F G', durations={4, 2}}
    expect(progression:duration()).to.be_equal_to(10)
    expect(progression:at(3.9):symbol()).to.be_equal_to('C')
    expect(progression:at(4):symbol()).to.be_equal_to('F')
    expect(progression:at(9):symbol()).to.be_equal_to('G')
    expect(progression:at(10)).to.be_nil()
    expect(progression:at(-1)).to.be_nil()
  end)

  it('should keep chords in the key when transposed', function()
    local progression = Progression{scale=c_major, numerals='I vi IV V'}
    expect(symbols(progression:transpose(3))).to.be_equal_to('Eb Cm Ab Bb')
    expect(table.concat(progression:transpose(3):numerals(), ' '))
      .to.be_equal_to('I vi IV V')
  end)

  it('should read every common progression', function()
    for name, numerals in pairs(musica.common_progressions) do
      local progression = Progression{scale=c_major, numerals=numerals}
      expect(#progression.chords > 2).to.be_truthy()
    end
  end)

  it('should join, and make figures', function()
    local progression =
      Progression{chords='C'} .. Progression{chords='G/B', durations=2}
    local figure = progression:to_figure()
    expect(figure.duration).to.be_equal_to(6)
    expect(#figure.notes).to.be_equal_to(6)
    local bass = progression:bass_line()
    expect(bass.notes[2].pitch).to.be_equal_to(Pitch.b2)
    local arpeggios = progression:to_figure{pattern=function(chord, duration)
      return musica.arpeggiate{chord=chord, duration=duration / 3}
    end}
    expect(arpeggios.notes[5].time > 4).to.be_truthy()
  end)

  it('should refuse numerals without a scale and durations of 0', function()
    expect(function() Progression{numerals='I'} end).to.throw()
    expect(function() Progression{chords='C', durations=0} end).to.throw()
    expect(function() Progression{} end).to.throw()
  end)
end)

describe('Voice leading', function()
  it('should keep common notes and move by step', function()
    expect(numbers(musica.lead_voices(Chord('C'), Chord('F'))))
      .to.be_equal_to('C4 F4 A4')
    expect(numbers(musica.lead_voices(Chord('C'), Chord('Am'))))
      .to.be_equal_to('C4 E4 A4')
  end)

  it('should keep the root, quality and bass', function()
    local led = musica.lead_voices(Chord('C'), Chord('G7/F'), {keep_bass=true})
    expect(led:symbol()).to.be_equal_to('G7/F')
  end)

  it('should have no parallel fifths or octaves', function()
    local progression = Progression{
      scale=c_major, numerals='I ii iii IV V vi I',
    }:lead_voices{first=Chord('C') / Pitch.c3}
    for i = 2, #progression.chords do
      local a = progression.chords[i - 1]:get_pitches()
      local b = progression.chords[i]:get_pitches()
      expect(#b).to.be_equal_to(4)
      for low = 1, 3 do
        for high = low + 1, 4 do
          local before = (tointeger(a[high]) - tointeger(a[low])) % 12
          local after = (tointeger(b[high]) - tointeger(b[low])) % 12
          local moves = tointeger(a[low]) ~= tointeger(b[low])
          expect(moves and before == after and (after == 0 or after == 7))
            .to.be_equal_to(false)
        end
      end
    end
  end)

  it('should stay near where they began', function()
    local numerals = ('I IV V I ii V I '):rep(20)
    for _, keep_bass in ipairs{false, true} do
      local progression = Progression{scale=c_major, numerals=numerals}
        :lead_voices{first=Chord('C') / Pitch.c3, keep_bass=keep_bass}
      for _, chord in ipairs(progression.chords) do
        local pitches = chord:get_pitches()
        for i, number in ipairs{48, 60, 64, 67} do
          expect(math.abs(tointeger(pitches[i]) - number) <= 12).to.be_truthy()
        end
      end
    end
  end)

  it('should have every note when there are voices enough', function()
    local from = Chord('C') / Pitch.c3
    for _, quality in ipairs{'', 'm', '7', 'maj7', 'm7', 'm7b5', 'dim7'} do
      for semitones = 0, 11 do
        local to = Chord('C' .. quality):transpose(semitones)
        for _, keep_bass in ipairs{false, true} do
          local led = musica.lead_voices(from, to, {keep_bass=keep_bass})
          local heard = {}
          for _, pitch in ipairs(led:get_pitches()) do
            heard[tointeger(pitch) % 12] = true
          end
          for _, pitch in ipairs(to:get_pitches()) do
            expect(heard[tointeger(pitch) % 12]).to.be_truthy()
          end
        end
      end
    end
  end)

  it('should keep a bass that is not in the chord', function()
    local led = Progression{chords='C F/G C'}:lead_voices{keep_bass=true}
    expect(symbols(led)).to.be_equal_to('C F/G C')
  end)

  it('should stay in a range, or say that it cannot', function()
    local led = musica.lead_voices(Chord('C'), Chord('G'),
      {lowest=Pitch.c4, highest=Pitch.c5})
    expect(tointeger(led.bass) >= 60).to.be_truthy()
    expect(function()
      musica.lead_voices(Chord('C'), Chord('G'), {lowest=60, highest=61})
    end).to.throw()
  end)
end)

describe('Cadences', function()
  it('should be named', function()
    local function cadence(first, second)
      return musica.cadence_of(c_major, Chord(first), Chord(second))
    end
    expect(cadence('G7', 'C')).to.be_equal_to('authentic')
    expect(cadence('Bdim', 'C')).to.be_equal_to('authentic')
    expect(cadence('F', 'C')).to.be_equal_to('plagal')
    expect(cadence('G', 'Am')).to.be_equal_to('deceptive')
    expect(cadence('Dm', 'G')).to.be_equal_to('half')
    expect(cadence('Gm', 'C')).to.be_nil()
    expect(cadence('Am', 'F')).to.be_nil()
  end)

  it('should have a leading tone in minor', function()
    local c_minor = Scale{tonic=Pitch.c4, mode=Mode.minor}
    expect(musica.cadence_of(c_minor, Chord('Bdim7'), Chord('Cm')))
      .to.be_equal_to('authentic')
    expect(musica.cadence_of(c_minor, Chord('Bbdim'), Chord('Cm')))
      .to.be_nil()
  end)

  it('should end invented progressions', function()
    for seed = 1, 20 do
      for _, name in ipairs{'authentic', 'plagal', 'deceptive', 'half'} do
        for length = 2, 6 do
          for _, mode in ipairs{Mode.major, Mode.minor} do
            local scale = Scale{tonic=Pitch.c4, mode=mode}
            local progression = musica.random_progression{scale=scale,
              seed=seed, length=length, cadence=name, size=3 + seed % 2}
            local chords = progression.chords
            expect(#chords).to.be_equal_to(length)
            expect(musica.cadence_of(scale, chords[length - 1],
              chords[length])).to.be_equal_to(name)
          end
        end
      end
    end
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
