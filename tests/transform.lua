local unit = require 'llx.unit'
local llx = require 'llx'
local musica = require 'musica'
local Figure = musica.Figure
local Rhythm = musica.Rhythm
local main_file = llx.main_file
local Pitch = musica.Pitch
local Mode = musica.Mode
local Scale = musica.Scale

_ENV = unit.create_test_env(_ENV)

local c_major = Scale{tonic=Pitch.c4, mode=Mode.major}

-- C E F# rest G
local function melody()
  return Figure{melody={
    {pitch=Pitch.c4, duration=1}, {pitch=Pitch.e4, duration=0.5},
    {pitch=Pitch.fsharp4, duration=0.5}, {duration=1},
    {pitch=Pitch.g4, duration=1}}}
end

local function write(figure)
  local parts = {}
  for i, note in ipairs(figure.notes) do
    local pitch = note.pitch
    parts[i] = (type(pitch) == 'number' and tostring(pitch) or pitch:name())
      .. ('@%g/%g'):format(note.time, note.duration)
  end
  return table.concat(parts, ' ')
end

local CASES = {
  {'invert', {}, 'C4@0/1 Ab3@1/0.5 Gb3@1.5/0.5 F3@3/1'},
  {'invert', {Pitch.e4}, 'G#4@0/1 E4@1/0.5 D4@1.5/0.5 C#4@3/1'},
  {'invert_in_scale', {c_major}, 'C4@0/1 A3@1/0.5 Gb3@1.5/0.5 F3@3/1'},
  {'transpose_in_scale', {c_major, -1},
   'B3@0/1 D4@1/0.5 E#4@1.5/0.5 F4@3/1'},
  {'sequence_in_scale', {c_major, 1, 1},
   'C4@0/1 E4@1/0.5 F#4@1.5/0.5 G4@3/1'},
  {'change_scale', {c_major, c_major:parallel(Mode.minor)},
   'C4@0/1 Eb4@1/0.5 F#4@1.5/0.5 G4@3/1'},
  {'fit_to_scale', {c_major}, 'C4@0/1 E4@1/0.5 F4@1.5/0.5 G4@3/1'},
  {'fit_to_chords', {musica.Chord('Am')},
   'C4@0/1 E4@1/0.5 E4@1.5/0.5 A4@3/1'},
  {'fit_to_range', {Pitch.c5, Pitch.c6},
   'C5@0/1 E5@1/0.5 F#5@1.5/0.5 G5@3/1'},
  {'retrograde', {}, 'G4@0/1 F#4@2/0.5 E4@2.5/0.5 C4@3/1'},
  {'retrograde_pitches', {}, 'G4@0/1 F#4@1/0.5 E4@1.5/0.5 C4@3/1'},
  {'rotate_pitches', {1}, 'E4@0/1 F#4@1/0.5 G4@1.5/0.5 C4@3/1'},
  {'stretch', {2}, 'C4@0/2 E4@2/1 F#4@3/1 G4@6/2'},
  {'with_rhythm', {Rhythm{-1, 1, 2}}, 'C4@1/1 E4@2/2'},
  {'displace', {1}, 'G4@0/1 C4@1/1 E4@2/0.5 F#4@2.5/0.5'},
  {'slice', {0.5, 1.75}, 'C4@0/0.5 E4@0.5/0.5 F#4@1/0.25'},
  {'quantize', {1}, 'C4@0/1 E4@1/0.5 F#4@2/0.5 G4@3/1'},
  {'swing', {0.75}, 'C4@0/1 E4@1/0.75 F#4@1.75/0.25 G4@3/1'},
  {'fill_gaps', {}, 'C4@0/1 E4@1/0.5 F#4@1.5/1.5 G4@3/1'},
  {'add_passing_tones', {c_major},
   'C4@0/0.5 D4@0.5/0.5 E4@1/0.5 F#4@1.5/0.5 G4@3/1'},
  {'add_neighbor_tones', {c_major, {shortest=1, degrees=-1}},
   'C4@0/0.5 B3@0.5/0.25 C4@0.75/0.25 E4@1/0.5 F#4@1.5/0.5 '
     .. 'G4@3/0.5 F4@3.5/0.25 G4@3.75/0.25'},
  {'trill', {c_major, {unit=0.5}},
   'C4@0/0.5 D4@0.5/0.5 E4@1/0.5 F#4@1.5/0.5 G4@3/0.5 A4@3.5/0.5'},
  {'simplify', {}, 'C4@0/1 E4@1/2 G4@3/1'},
}

describe('Transformations', function()
  for _, case in ipairs(CASES) do
    it('should ' .. case[1] .. ' to ' .. case[3], function()
      local original = melody()
      local result = original[case[1]](original,
        case[2][1], case[2][2], case[2][3])
      expect(write(result)).to.be_equal_to(case[3])
      -- The original stays as it was.
      expect(original == melody()).to.be_truthy()
    end)
  end

  it('should undo themselves', function()
    local figure = melody()
    expect(figure:invert():invert() == figure).to.be_truthy()
    expect(figure:retrograde():retrograde() == figure).to.be_truthy()
    expect(figure:invert_in_scale(c_major):invert_in_scale(c_major) == figure)
      .to.be_truthy()
    expect(figure:displace(1.5):displace(-1.5):retrograde():retrograde()
      == figure).to.be_truthy()
  end)

  it('should keep numbers as numbers', function()
    local figure = Figure{melody={{pitch=60, duration=1},
                                  {pitch=66, duration=1}}}
    expect(write(figure:transpose_in_scale(c_major, 1)))
      .to.be_equal_to('62@0/1 68@1/1')
    expect(write(figure:invert())).to.be_equal_to('60@0/1 54@1/1')
  end)

  it('should keep chords together', function()
    local figure = Figure{notes={
      {pitch=60, time=0, duration=1}, {pitch=64, time=0, duration=1},
      {pitch=67, time=1, duration=2}}}
    expect(write(figure:retrograde_pitches()))
      .to.be_equal_to('67@0/1 60@1/2 64@1/2')
    expect(function() figure:trill(c_major) end).to.throw()
  end)

  it('should add a second voice', function()
    local figure = Figure{melody={{pitch=Pitch.c4, duration=1}}}
    expect(write(figure:harmonize_in_scale(c_major, 2)))
      .to.be_equal_to('C4@0/1 E4@0/1')
  end)

  it('should follow a progression on the beat', function()
    local figure = Figure{melody={
      {pitch=Pitch.d4, duration=0.5}, {pitch=Pitch.d4, duration=0.5},
      {pitch=Pitch.c4, duration=1}}}
    local progression = musica.Progression{chords='C G', durations=1}
    expect(write(figure:fit_to_chords(progression, 1)))
      .to.be_equal_to('C4@0/0.5 D4@0.5/0.5 B3@1/1')
  end)

  it('should fade the volume', function()
    local faded = melody():fade(0.2, 0.8)
    expect(faded.notes[1].volume).to.be_equal_to(0.2)
    expect(math.abs(faded.notes[2].volume - 0.4) < 1e-9).to.be_truthy()
    expect(math.abs(faded.notes[4].volume - 0.8) < 1e-9).to.be_truthy()
  end)

  it('should give the same variation for a seed on every Lua', function()
    local figure = Figure{melody={
      {pitch=Pitch.c4, duration=1}, {pitch=Pitch.e4, duration=1},
      {pitch=Pitch.g4, duration=1}, {pitch=Pitch.c5, duration=1}}}
    expect(write(figure:shuffle_pitches(2)))
      .to.be_equal_to(write(figure:shuffle_pitches(2)))
    expect(write(figure:vary(c_major, {seed=1, amount=1})))
      .to.be_equal_to('C4@0/1 E4@1/0.5 E4@1.5/0.5 A4@2/1 C5@3/1')
    for seed = 1, 30 do
      local varied = figure:vary(c_major, {seed=seed, amount=1})
      for _, note in ipairs(varied.notes) do
        expect(c_major:contains(note.pitch)).to.be_truthy()
      end
      expect(varied.notes[1] == figure.notes[1]).to.be_truthy()
      expect(varied.notes[#varied.notes] == figure.notes[4]).to.be_truthy()
      expect(varied.duration).to.be_equal_to(4)
    end
  end)

  it('should humanize within bounds', function()
    local figure = melody():humanize{seed=4, time=0.1, volume=0.5}
    for i, note in ipairs(figure.notes) do
      expect(note.time >= 0 and note.volume >= 0 and note.volume <= 1)
        .to.be_truthy()
      expect(math.abs(note.time - melody().notes[i].time) <= 0.1)
        .to.be_truthy()
    end
  end)

  it('should accept an empty figure', function()
    local empty = Figure{duration=2, notes={}}
    for _, case in ipairs(CASES) do
      local result = empty[case[1]](empty,
        case[2][1], case[2][2], case[2][3])
      expect(#result.notes).to.be_equal_to(0)
    end
    expect(#empty:fade(0, 1).notes).to.be_equal_to(0)
  end)

  it('should refuse what makes no sense', function()
    expect(function() melody():stretch(0) end).to.throw()
    expect(function() melody():swing(1) end).to.throw()
    expect(function() melody():slice(2, 1) end).to.throw()
    expect(function() melody():fit_to_range(60, 65) end).to.throw()
    expect(function() melody():invert_in_scale() end).to.throw()
    expect(function()
      melody():vary(c_major, {changes={'explode'}})
    end).to.throw()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
