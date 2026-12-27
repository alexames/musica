local unit = require 'llx.unit'
local llx = require 'llx'
local channel_module = require 'musica.channel'
local figure_module = require 'musica.figure'
local lilypond = require 'musica.lilypond'
local meter_module = require 'musica.meter'
local mode_module = require 'musica.mode'
local note_module = require 'musica.note'
local pitch_module = require 'musica.pitch'
local pitch_interval_module = require 'musica.pitch_interval'
local scale_module = require 'musica.scale'
local song_module = require 'musica.song'
local tempo_module = require 'musica.tempo'
local time_signature_module = require 'musica.time_signature'
local timeline_module = require 'musica.timeline'

local Channel = channel_module.Channel
local Figure = figure_module.Figure
local FigureInstance = channel_module.FigureInstance
local List = llx.List
local Mode = mode_module.Mode
local Note = note_module.Note
local Pitch = pitch_module.Pitch
local PitchInterval = pitch_interval_module.PitchInterval
local Scale = scale_module.Scale
local Song = song_module.Song
local Tempo = tempo_module.Tempo
local TimeSignature = time_signature_module.TimeSignature
local Timeline = timeline_module.Timeline
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

local function meter_of(numerator, denominator)
  return meter_module.meter_from_time_signature(
    TimeSignature{numerator=numerator, denominator=denominator})
end

local function channel_of(notes, args)
  local channel = Channel(nil, args)
  channel.figure_instances:insert(
    FigureInstance(0, Figure{duration=0, notes=notes}))
  return channel
end

local function song_of(notes, args)
  local song = Song(args)
  song.channels = List{channel_of(notes, {part_name='Solo'})}
  return song
end

-- The music of a song with one channel.
local function music_of(notes, args)
  local song = song_of(notes, args)
  return lilypond.channel_to_lilypond(song.channels[1], song)
end

-- Notes one after another, from {pitch, duration} pairs.
local function line_of(pairs_)
  local notes, time = List{}, 0
  for _, pair in ipairs(pairs_) do
    if pair[1] then
      notes:insert(Note{pitch=pair[1], time=time, duration=pair[2]})
    end
    time = time + pair[2]
  end
  return notes
end

-- Reads music back into "pitch time duration" strings, sorted. Checks that
-- every bar check falls on a multiple of `measure`.
local function read_music(text, measure)
  local sounding = {}
  local scale_of_time = 1
  local function read_voice(voice)
    local time = 0
    local tied
    for token in voice:gsub('<[^<>]*>', function(chord)
      return (chord:gsub(' ', '_'))
    end):gmatch('%S+') do
      if token == '|' then
        if math.abs(time / measure - math.floor(time / measure + 0.5))
            > 1e-9 then
          error('bar check failed at ' .. time)
        end
      elseif token == '\\tuplet' or token == '{' then
        -- Read with the ratio.
      elseif token:match('^%d+/%d+$') then
        local count, normal = token:match('^(%d+)/(%d+)$')
        scale_of_time = normal / count
      elseif token == '}' then
        scale_of_time = 1
      else
        local pitch, value, dots, scaling, tie =
          token:match("^([^%d~]+)(%d+)(%.*)([*%d/]*)(~?)$")
        if not pitch then error('cannot read ' .. token) end
        local duration = 4 / value * (2 - 0.5 ^ #dots) * scale_of_time
        local numerator, denominator = scaling:match('^%*(%d+)/(%d+)$')
        if numerator then duration = duration * numerator / denominator end
        if tied then
          if tied.pitch ~= pitch then error('bad tie to ' .. token) end
          tied.duration = tied.duration + duration
        elseif not pitch:match('^[rRs]$') then
          tied = {pitch=pitch, time=time, duration=duration}
          table.insert(sounding, tied)
        end
        if tie == '' then tied = nil end
        time = time + duration
      end
    end
  end
  local voices = text:match('^<< (.*) >>$')
  if voices then
    for voice in (voices .. ' \\\\'):gmatch('{ (.-) }%s*\\\\') do
      read_voice(voice)
    end
  else
    read_voice(text)
  end
  local lines = List{}
  for _, note in ipairs(sounding) do
    for pitch in note.pitch:gsub('[<>]', ''):gmatch('[^_]+') do
      lines:insert(string.format('%s %.3f %.3f',
        pitch, note.time, note.duration))
    end
  end
  table.sort(lines)
  return lines
end

local function expected_reading(notes)
  local lines = List{}
  for _, note in ipairs(notes) do
    lines:insert(string.format('%s %.3f %.3f',
      lilypond.pitch_to_lilypond(note.pitch), note.time, note.duration))
  end
  table.sort(lines)
  return lines
end

describe('LilyPond pitches', function()
  it('should write the spelling and the octave', function()
    local cases = {
      {Pitch.c4, "c'"}, {Pitch.c3, 'c'}, {Pitch.c2, 'c,'},
      {Pitch.fsharp5, "fis''"}, {Pitch.bflat2, 'bes,'},
      {Pitch.dflat4, "des'"}, {Pitch.csharp4, "cis'"},
    }
    for _, case in ipairs(cases) do
      expect(lilypond.pitch_to_lilypond(case[1])).to.be_equal_to(case[2])
    end
  end)

  it('should write a MIDI note number', function()
    expect(lilypond.pitch_to_lilypond(60)).to.be_equal_to("c'")
    expect(lilypond.pitch_to_lilypond(61)).to.be_equal_to("cis'")
    expect(lilypond.pitch_to_lilypond(60.0,
      Scale{tonic=Pitch.c4, mode=Mode.major})).to.be_equal_to("c'")
  end)

  it('should respell what LilyPond cannot write', function()
    expect(lilypond.pitch_to_lilypond(Pitch.c4 + PitchInterval{
      number=0, semitone_interval=3})).to.be_equal_to("dis'")
  end)

  it('should spell a number as the key does', function()
    local key = Scale{tonic=Pitch.aflat4, mode=Mode.major}
    expect(lilypond.pitch_to_lilypond(61, key)).to.be_equal_to("des'")
    expect(music_of({Note{pitch=61, duration=4}}, {key=key}))
      .to.be_equal_to("des'1")
  end)
end)

describe('LilyPond rhythms', function()
  it('should write note values, dots and ties', function()
    local cases = {
      {4, "c'1"}, {1, "c'4"}, {0.0625, "c'64"}, {1.5, "c'4."},
      {3.5, "c'2.."}, {2.5, "c'2~ c'8"}, {5, "c'1~ c'4"},
      {1/3, "c'16*4/3"},
    }
    for _, case in ipairs(cases) do
      expect(lilypond.note_to_lilypond(
        Note{pitch=Pitch.c4, duration=case[1]})).to.be_equal_to(case[2])
    end
    expect(lilypond.rest_to_lilypond(2.5)).to.be_equal_to('r2 r8')
  end)

  it('should return what is left to tie', function()
    local value, rest = lilypond.duration_to_lilypond(2.5)
    expect(value).to.be_equal_to('2')
    expect(rest).to.be_equal_to(0.5)
    value, rest = lilypond.duration_to_lilypond(3)
    expect(value).to.be_equal_to('2.')
    expect(rest).to.be_equal_to(0)
  end)

  it('should write triplets', function()
    local C, D, E = Pitch.c4, Pitch.d4, Pitch.e4
    expect(music_of(line_of{{C, 1/3}, {D, 1/3}, {E, 1/3}, {C, 3}}))
      .to.be_equal_to("\\tuplet 3/2 { c'8 d'8 e'8 } c'2.")
    expect(music_of(line_of{{C, 2/3}, {D, 2/3}, {E, 2/3}, {C, 2}}))
      .to.be_equal_to("\\tuplet 3/2 { c'4 d'4 e'4 } c'2")
  end)

  it('should write a triplet timed in MIDI ticks', function()
    local C, D, E = Pitch.c4, Pitch.d4, Pitch.e4
    expect(music_of(line_of{{C, 32/96}, {D, 32/96}, {E, 32/96}, {C, 3}}))
      .to.be_equal_to("\\tuplet 3/2 { c'8 d'8 e'8 } c'2.")
    expect(music_of{
      Note{pitch=C, time=0, duration=41/123},
      Note{pitch=D, time=0.332, duration=0.335},
      Note{pitch=E, time=0.667, duration=0.333},
      Note{pitch=C, time=1, duration=3},
    }).to.be_equal_to("\\tuplet 3/2 { c'8 d'8 e'8 } c'2.")
  end)

  it('should write quintuplets and septuplets', function()
    for _, count in ipairs{5, 7} do
      local line = {}
      for i = 1, count do line[i] = {Pitch.c4, 1 / count} end
      line[count + 1] = {Pitch.d4, 3}
      expect(music_of(line_of(line))).to.be_equal_to(
        '\\tuplet ' .. count .. '/4 { ' .. ("c'16 "):rep(count)
          .. "} d'2.")
    end
  end)

  local function run(count, length, gate, args)
    local notes = {}
    for i = 0, count - 1 do
      notes[i + 1] = Note{pitch=Pitch.c4, time=i * length,
                          duration=length * gate}
    end
    return music_of(notes, args)
  end

  it('should write short and overlapping playing at full length', function()
    local triplets = ("\\tuplet 3/2 { c'8 c'8 c'8 } "):rep(4):sub(1, -2)
    for _, gate in ipairs{0.9, 0.95, 1.04} do
      expect(run(4, 1, gate)).to.be_equal_to("c'4 c'4 c'4 c'4")
      expect(run(12, 1 / 3, gate)).to.be_equal_to(triplets)
    end
    expect(run(4, 1, 0.5)).to.be_equal_to(
      ("c'8 r8 "):rep(4):sub(1, -2))
  end)

  it('should read tuplets rounded to 96 ticks a beat', function()
    for _, count in ipairs{3, 5, 6, 7, 9} do
      local exact, rounded = {}, {}
      for i = 0, count * 4 - 1 do
        local function tick(n) return math.floor(n * 96 / count + 0.5) / 96 end
        exact[i + 1] = Note{pitch=60, time=i / count, duration=1 / count}
        rounded[i + 1] = Note{pitch=60, time=tick(i),
                              duration=tick(i + 1) - tick(i)}
      end
      expect(music_of(rounded)).to.be_equal_to(music_of(exact))
    end
  end)

  it('should write a septuplet that starts off the beat', function()
    local notes = {}
    for i = 0, 6 do
      notes[i + 1] = Note{pitch=60, time=0.5 + i / 7, duration=1 / 7}
    end
    expect(read_music(music_of(notes), 4))
      .to.be_equal_to(expected_reading(notes))
  end)

  it('should gather a chord played unevenly', function()
    expect(music_of{
      Note{pitch=60, time=0.03, duration=1},
      Note{pitch=64, time=0, duration=0.95},
      Note{pitch=67, time=0.05, duration=0.9},
      Note{pitch=60, time=1.02, duration=3},
    }).to.be_equal_to("<c' e' g'>4 c'2.")
  end)

  it('should keep exact beats around an uneven note', function()
    local notes = List{}
    for i = 0, 4 do
      notes:insert(Note{pitch=60 + i, time=i / 5, duration=1 / 5})
    end
    for i = 0, 23 do
      notes:insert(Note{pitch=40 + i, time=1 + i / 24, duration=1 / 24})
    end
    local exact = music_of(notes, {meter=meter_of(2, 4)})
    notes:insert(Note{pitch=72, time=3.97, duration=1})
    local music = music_of(notes, {meter=meter_of(2, 4)})
    expect(music:sub(1, #exact)).to.be_equal_to(exact)
  end)

  it('should start with a change just after the start', function()
    local song = song_of({Note{pitch=60, time=0, duration=4}}, {
      tempo=Timeline{{0, Tempo(120)}, {1 / 960, Tempo(60)}},
      key=Timeline{{1 / 960, Scale{tonic=Pitch.d4, mode=Mode.major}}}})
    local part = lilypond.part_to_lilypond(song.channels[1], song, 1)
    expect(part:find('4 = 60', 1, true)).to_not.be_nil()
    expect(part:find('4 = 120', 1, true)).to.be_nil()
    expect(part:find('\\key d', 1, true)).to_not.be_nil()
  end)

  it('should write a meter change at any time', function()
    for _, time in ipairs{4 / 3, 1.2, 4.05, 2 / 7} do
      local song = song_of({Note{pitch=60, time=0, duration=12}},
        {meter=Timeline{{0, meter_of(4, 4)}, {time, meter_of(3, 4)}}})
      expect(lilypond.part_to_lilypond(song.channels[1], song, 1)
        :find('\\time 3/4', 1, true)).to_not.be_nil()
    end
  end)

  it('should write uneven playing plainly', function()
    local state = 5
    local function jitter(size)
      state = state * 48271 % 2147483647
      return (state / 2147483647 * 2 - 1) * size
    end
    local chords, eighths = {}, {}
    for i = 0, 7 do
      for _, pitch in ipairs{60, 64, 67} do
        table.insert(chords, Note{pitch=pitch,
          time=math.max(0, i + jitter(0.05)), duration=1 + jitter(0.05)})
      end
      table.insert(eighths, Note{pitch=60,
        time=math.max(0, i / 2 + jitter(0.03)), duration=0.5 + jitter(0.05)})
    end
    local measure = ("<c' e' g'>4 "):rep(4):sub(1, -2)
    expect(music_of(chords)).to.be_equal_to(measure .. ' |\n  ' .. measure)
    expect(music_of(eighths)).to.be_equal_to(("c'8 "):rep(8):sub(1, -2))
  end)

  it('should write notes shorter than a sixty-fourth', function()
    expect(run(32, 1 / 32, 1, {meter=meter_of(1, 4)}))
      .to.be_equal_to(("c'128 "):rep(32):sub(1, -2))
  end)

  it('should not take much longer for a long song', function()
    local start = os.clock()
    run(16000, 0.25, 1)
    expect(os.clock() - start).to.be_less_than(8)
  end)

  it('should tie a note across a bar line', function()
    expect(music_of(line_of{{Pitch.c4, 3}, {Pitch.d4, 2}, {Pitch.e4, 3}}))
      .to.be_equal_to("c'2. d'4~ |\n  d'4 e'2.")
  end)

  it('should rest for whole measures', function()
    expect(music_of({Note{pitch=Pitch.c4, time=6, duration=3}},
      {meter=meter_of(3, 4)}))
      .to.be_equal_to("R1*3/4 |\n  R1*3/4 |\n  c'2.")
    expect(music_of{Note{pitch=Pitch.c4, time=4, duration=4}})
      .to.be_equal_to("R1 |\n  c'1")
  end)

  it('should write equal notes that start together as a chord', function()
    expect(music_of{
      Note{pitch=Pitch.g4, duration=4},
      Note{pitch=Pitch.c4, duration=4},
      Note{pitch=Pitch.c4, duration=4},
    }).to.be_equal_to("<c' g'>1")
  end)

  it('should put overlapping notes in separate voices', function()
    expect(music_of{
      Note{pitch=Pitch.c4, time=0, duration=4},
      Note{pitch=Pitch.e4, time=1, duration=1},
    }).to.be_equal_to("<< { c'1 }\n  \\\\ { s4 e'4 s2 } >>")
  end)

  it('should reject a note before the song starts', function()
    expect(function()
      music_of{Note{pitch=60, time=-1, duration=1}}
    end).to.throw()
  end)

  it('should write no music for a channel without notes', function()
    expect(music_of{}).to.be_equal_to('')
  end)

  it('should keep the time of every note', function()
    -- A small generator, so that every Lua version tests the same songs.
    local state = 7
    local function random(n)
      state = (state * 1103 + 12345) % 65536
      return math.floor(state / 65536 * n) + 1
    end
    local steps = {1/4, 1/2, 1, 1/3, 2/3, 1/6, 1/5, 2/5, 1/7, 3/4, 3/2, 4/3}
    local signatures = {{4, 4}, {3, 4}, {6, 8}, {7, 8}, {5, 16}, {2, 2}}
    for _ = 1, 150 do
      local signature = signatures[random(#signatures)]
      local notes = List{}
      for voice = 1, random(3) do
        -- Some voices start their runs off the beat.
        local time = (random(4) - 1) / 4
        local offset = time
        for _ = 1, 6 + random(6) do
          -- A run of one step fills whole beats, as music does.
          local step = steps[random(#steps)]
          local count = 1
          while step * count % 1 > 1e-9 and 1 - step * count % 1 > 1e-9 do
            count = count + 1
          end
          if random(4) > 1 then
            for i = 0, count - 1 do
              notes:insert(Note{pitch=Pitch{midi_index=40 + voice * 12
                  + random(12)},
                time=time + i * step, duration=step})
            end
          end
          time = math.floor(time - offset + count * step + 0.5) + offset
        end
      end
      if #notes > 0 then
        local text = music_of(notes, {meter=meter_of(
          signature[1], signature[2])})
        expect(read_music(text, signature[1] * 4 / signature[2]))
          .to.be_equal_to(expected_reading(notes))
      end
    end
  end)
end)

describe('LilyPond signatures and headers', function()
  it('should write the denominator of the meter', function()
    expect(lilypond.meter_to_lilypond(meter_of(6, 8)))
      .to.be_equal_to('\\time 6/8')
    expect(lilypond.meter_to_lilypond(
      TimeSignature{numerator=7, denominator=8})).to.be_equal_to('\\time 7/8')
    expect(lilypond.meter_to_lilypond(nil)).to.be_equal_to('\\time 4/4')
  end)

  it('should write the mode of the key', function()
    local function key(tonic, mode)
      return lilypond.key_to_lilypond(Scale{tonic=tonic, mode=mode})
    end
    expect(key(Pitch.a4, Mode.minor)).to.be_equal_to('\\key a \\minor')
    expect(key(Pitch.bflat3, Mode.major))
      .to.be_equal_to('\\key bes \\major')
    expect(key(Pitch.d4, Mode.dorian)).to.be_equal_to('\\key d \\dorian')
    expect(key(Pitch.b3, Mode.locrian))
      .to.be_equal_to('\\key b \\locrian')
  end)

  it('should write harmonic minor as minor', function()
    local W, H = PitchInterval.whole, PitchInterval.half
    local harmonic_minor =
      Mode(List{W, H, W, W, H, PitchInterval.augmented_second, H})
    expect(lilypond.key_to_lilypond(
      Scale{tonic=Pitch.c4, mode=harmonic_minor}))
      .to.be_equal_to('\\key c \\minor')
  end)

  it('should round a tempo to whole beats', function()
    expect(lilypond.tempo_to_lilypond(Tempo(92.5)))
      .to.be_equal_to('\\tempo 4 = 93')
    expect(lilypond.tempo_to_lilypond(Tempo(0.4)))
      .to.be_equal_to('\\tempo 4 = 1')
    expect(lilypond.tempo_to_lilypond(Tempo{marking='andante'}))
      .to.be_equal_to('\\tempo "Andante" 4 = 92')
  end)

  it('should escape quotes and backslashes', function()
    local song = song_of({Note{pitch=60, duration=4}},
      {title='My "Song" \\ Two', arranger='"A"'})
    song.channels[1].part_name = 'The "Lead"'
    local score = song:tolilypond().Conductor
    local function has(text)
      expect(score:find(text, 1, true)).to_not.be_nil()
    end
    has('title = "My \\"Song\\" \\\\ Two"')
    has('arranger = "Arr. \\"A\\""')
    has('instrumentName = "The \\"Lead\\""')
  end)

  it('should not cut a character of a part name in half', function()
    local song = song_of({Note{pitch=60, duration=4}})
    song.channels[1].part_name = 'Fl\195\182te'
    expect(song:tolilypond().Conductor
      :find('shortInstrumentName = "Fl\195\182."', 1, true))
      .to_not.be_nil()
  end)
end)

describe('LilyPond changes', function()
  it('should measure by the meter in force', function()
    local meter = Timeline{{0, meter_of(3, 4)}, {3, meter_of(2, 4)}}
    expect(music_of({Note{pitch=Pitch.c4, duration=7}}, {meter=meter}))
      .to.be_equal_to("c'2.~ |\n  c'2~ |\n  c'2")
  end)

  it('should shorten a measure that a new meter interrupts', function()
    local meter = Timeline{{0, meter_of(4, 4)}, {2, meter_of(3, 4)}}
    local song = song_of({Note{pitch=Pitch.c4, duration=5}}, {meter=meter})
    expect(lilypond.channel_to_lilypond(song.channels[1], song))
      .to.be_equal_to("c'2~ |\n  c'2.")
    local part = lilypond.part_to_lilypond(song.channels[1], song, 1)
    expect(part:find('  \\time 2/4\n', 1, true)).to_not.be_nil()
    expect(part:find('partAChanges = { s4*2/1 \\time 3/4 s4*3/1 }', 1, true))
      .to_not.be_nil()
  end)

  it('should write tempo and key changes at their times', function()
    local song = song_of({Note{pitch=61, time=0, duration=4},
                          Note{pitch=61, time=4, duration=4}}, {
      tempo=Timeline{{0, Tempo(100)}, {2.5, Tempo(80)}},
      key=Timeline{{0, Scale{tonic=Pitch.d4, mode=Mode.major}},
                   {4, Scale{tonic=Pitch.aflat4, mode=Mode.major}}},
    })
    local part = lilypond.part_to_lilypond(song.channels[1], song, 1)
    local function has(text)
      expect(part:find(text, 1, true)).to_not.be_nil()
    end
    has('  \\key d \\major\n')
    has('  \\tempo 4 = 100\n')
    has('{ s4*5/2 \\tempo 4 = 80 s4*3/2 \\key aes \\major s4*4/1 }')
    has('<< \\partAChanges \\partAMusic >>')
    has("cis'1 |\n  des'1")
  end)

  it('should fill every channel to the end of the song', function()
    local song = Song()
    song.channels = List{
      channel_of{Note{pitch=60, time=4, duration=4}},
      channel_of{Note{pitch=60, time=0, duration=4}},
      channel_of{},
    }
    expect(lilypond.channel_to_lilypond(song.channels[2], song))
      .to.be_equal_to("c'1 |\n  R1")
    expect(lilypond.channel_to_lilypond(song.channels[3], song))
      .to.be_equal_to("R1 |\n  R1")
  end)
end)

describe('Song:tolilypond', function()
  it('should return every part, whatever the names', function()
    local song = Song()
    for i, name in ipairs{
        'Violin', 'Violin', 'Violin 2', 'Conductor', 'Violin'} do
      song.channels:insert(channel_of(
        {Note{pitch=59 + i, duration=4}}, {part_name=name}))
    end
    local engravings = song:tolilypond()
    local function sounds(name, pitch)
      expect(engravings[name]:find(pitch .. '1', 1, true)).to_not.be_nil()
    end
    sounds('Violin', "c'")
    sounds('Violin 3', "cis'")
    sounds('Violin 2', "d'")
    sounds('Conductor 2', "dis'")
    sounds('Violin 4', "e'")
    expect(engravings.Conductor:find('\\new StaffGroup', 1, true))
      .to_not.be_nil()
  end)
end)

describe('Sheet music for players', function()
  local musica = require 'musica'
  local midi = require 'lua-midi'
  local Pitch = musica.Pitch
  local Articulation = musica.Articulation

  local function engrave(melody, channel_args, song_args)
    local song = musica.Song(song_args)
    song:make_channel(midi.instrument.violin, channel_args).figure_instances
      :insert(musica.FigureInstance(0, musica.Figure{melody=melody}))
    return song:tolilypond().Conductor
  end

  local function has(text, part)
    if not text:find(part, 1, true) then
      error('no ' .. part .. ' in:\n' .. text)
    end
  end

  it('should write articulations, and dynamics where they change', function()
    local mf, f = musica.dynamics.mf, musica.dynamics.f
    has(engrave{
      {pitch=Pitch.c5, duration=1, volume=mf,
       articulation=Articulation.staccato},
      {pitch=Pitch.d5, duration=1, volume=mf},
      {pitch=Pitch.e5, duration=5, volume=f,
       articulation=Articulation.accent}},
      "c''4-.\\mf d''4 e''2->\\f~ |\n  e''2. r4")
  end)

  it('should write what a transposing instrument reads', function()
    local text = engrave({{pitch=Pitch.c5, duration=2},
                          {pitch=63, duration=2}},
      {transposition=-2},
      {key=musica.Scale{tonic=Pitch.bflat4, mode=musica.Mode.major}})
    has(text, '\\key c \\major')
    has(text, '\\transposition bes')
    has(text, "d''2 f'2")
  end)

  it('should write drums on a drum staff', function()
    local text = engrave({{pitch=midi.percussion.bass_drum_1, duration=1},
                          {pitch=38, duration=3}}, {percussion=true})
    has(text, '\\new DrumStaff')
    has(text, '\\drummode {')
    has(text, 'bd4 sna2.')
    expect(text:find('\\clef', 1, true)).to.be_nil()
    -- One without a name is not left out.
    has(engrave({{pitch=100, duration=4}}, {percussion=true}), 'cb1')
  end)

  it('should write a grand staff', function()
    local text = engrave({{pitch=Pitch.c5, duration=2},
                          {pitch=Pitch.c3, duration=2}}, {clef='grand'})
    has(text, '\\new PianoStaff')
    has(text, "c''2 r2")
    has(text, 'r2 c2')
  end)

  it('should choose the bass clef for low notes', function()
    has(engrave{{pitch=Pitch.c3, duration=4}}, '\\clef bass')
    has(engrave{{pitch=Pitch.c5, duration=4}}, '\\clef treble')
    has(engrave({{pitch=Pitch.c3, duration=4}}, {clef='treble_8'}),
        '\\clef "treble_8"')
  end)

  it('should write a pickup', function()
    has(engrave({{pitch=Pitch.g4, duration=1}, {pitch=Pitch.c5, duration=3}},
      nil, {pickup=1, meter=musica.waltz_time}), "g'4 |\n  c''2.")
  end)

  it('should write chord symbols', function()
    has(engrave({{pitch=Pitch.c5, duration=8}}, nil,
      {harmony=musica.Progression{chords='C G7/B'}}), '"C"4*4/1 "G7/B"4*4/1')
    has(engrave({{pitch=Pitch.c5, duration=4}}, nil,
      {harmony=musica.Timeline{{2, musica.Chord('Am')}}}),
      '\\skip 4*2/1 "Am"4*2/1')
  end)

  it('should leave room for long names', function()
    has(engrave({{pitch=Pitch.c5, duration=4}},
      {part_name='Clarinet in B flat'}), 'indent = 40\\mm')
  end)
end)

describe('Sheet music of several voices and parts', function()
  local musica = require 'musica'
  local Dynamic, dynamics = musica.Dynamic, musica.dynamics

  local function n(pitch, time, duration, dynamic)
    return Note{pitch=pitch, time=time, duration=duration, volume=dynamic}
  end

  local function solo(notes, args, song_args)
    local song = Song(song_args)
    args.part_name = args.part_name or 'Solo'
    song.channels = List{channel_of(notes, args)}
    return song:tolilypond().Solo
  end

  local function has(text, wanted)
    if not text:find(wanted, 1, true) then
      error(('no %s in:\n%s'):format(wanted, text))
    end
  end

  local function count(text, wanted)
    local total, position = 0, 1
    while true do
      local _, finish = text:find(wanted, position, true)
      if not finish then return total end
      total, position = total + 1, finish + 1
    end
  end

  it('should write a rest in a pickup that a part does not play', function()
    local song = Song{pickup=1}
    song.channels = List{channel_of({n(60, 0, 2)}, {part_name='A'}),
                         channel_of({n(60, 1, 4)}, {part_name='B'})}
    has(song:tolilypond().B, 'r4 |')
  end)

  it('should choose a clef for what is written', function()
    has(solo({n(51, 0, 1), n(55, 1, 1)}, {transposition=-21}), 'clef treble')
    has(solo({n(51, 0, 1), n(55, 1, 1)}, {}), 'clef bass')
  end)

  it('should write one dynamic for voices that share it', function()
    local text = solo({n(48, 0, 4, dynamics.mf), n(72, 0, 2, dynamics.mf),
                       n(74, 2, 2, dynamics.mf)}, {})
    expect(count(text, '\\mf')).to.be_equal_to(1)
  end)

  it('should write a dynamic again after another voice changed it', function()
    local text = solo({
      n(72, 0, 4, dynamics.f), n(48, 0, 2, dynamics.f),
      n(72, 4, 4, dynamics.p),
      n(72, 8, 4, dynamics.p), n(48, 8, 2, dynamics.f)}, {})
    expect(count(text, '\\f')).to.be_equal_to(2)
  end)

  it('should write the dynamics of voices that differ', function()
    local text = solo({
      n(72, 0, 4, dynamics.f), n(48, 1, 1, dynamics.p), n(50, 2, 1, dynamics.p),
      n(72, 4, 4, dynamics.f)}, {})
    expect(count(text, '\\f')).to.be_equal_to(1)
    expect(count(text, '\\p')).to.be_equal_to(1 + count(text, '\\part'))
  end)

  it('should mark a voice that has no mark of its own', function()
    local text = solo({
      n(72, 0, 1, dynamics.p), n(48, 0, 4, dynamics.p), n(74, 1, 3, dynamics.f),
      n(76, 4, 4, dynamics.f), n(50, 4, 2, dynamics.p),
      n(48, 6, 2, dynamics.p)}, {})
    has(text, 'd2\\p c2')
    has(text, "d''2.\\f |\n  e''1 }")
  end)

  it('should share dynamics again when a voice has stopped', function()
    local text = solo({
      n(72, 0, 4, dynamics.f), n(60, 0, 2, dynamics.f), n(48, 1, 1, dynamics.p),
      n(72, 4, 4, dynamics.mf), n(60, 4, 2, dynamics.mf),
      n(72, 8, 4, dynamics.p), n(60, 8, 2, dynamics.p)}, {})
    local before = count(text, '\\part')
    expect(count(text, '\\p') - before).to.be_equal_to(2)
  end)

  it('should write the dynamic of the melody in a chord', function()
    has(solo({n(48, 0, 4, dynamics.p), n(72, 0, 4, dynamics.f)}, {}), '1\\f')
  end)

  it('should spell chord symbols as a respelled key', function()
    has(solo({n(60, 0, 4)}, {transposition=-9}, {
      key=Scale{tonic=Pitch.fsharp4, mode=Mode.major},
      harmony=musica.Progression{chords='F# C#7/E# D#m'}}),
      '"Eb"4*4/1 "Bb7/D"4*4/1 "Cm"4*4/1')
  end)

  it('should give both staves of a piano the same rhythm', function()
    local text = solo({n(53, 7.509375, 0.572917), n(72, 6.966667, 0.701042),
                       n(71, 5.079167, 1.416667)}, {clef='grand'})
    expect(text:find('~%s*}')).to.be_nil()
  end)

  it('should leave room for the music beside a long name', function()
    has(solo({n(60, 0, 1)}, {instrument=nil, part_name='Solo'}), 'layout { }')
    local song = Song{}
    song.channels = List{channel_of({n(60, 0, 1)}, {part_name=('x'):rep(90)})}
    has(song:tolilypond().Conductor, 'indent = 60')
    song.channels[1].part_name = ('\208\163'):rep(14)
    has(song:tolilypond().Conductor, 'indent = 32')
  end)

  it('should write every chord symbol, as the part reads it', function()
    local harmony = musica.Progression{chords='C F G C'}
    local notes = {n(60, 0, 4)}
    has(solo(notes, {}, {harmony=harmony}), '"G"4*4/1 "C"4*4/1')
    has(solo(notes, {transposition=-2}, {harmony=harmony}),
      '"D"4*4/1 "G"4*4/1 "A"4*4/1 "D"4*4/1')
    has(solo(notes, {transposition=-12}, {harmony=harmony}), '"C"4*4/1 "F"')
  end)

  it('should write a dynamic that LilyPond does not know', function()
    local sffp = Dynamic('sforzato', 'sffp', 0.9)
    has(solo({n(60, 0, 4, sffp)}, {}), 'c\'1-#(make-dynamic-script "sffp")')
  end)

  it('should write two drums of one name as one note', function()
    has(solo({n(32, 0, 4), n(33, 0, 4)}, {percussion=true}), ' wbh1')
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
