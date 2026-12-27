local unit = require 'llx.unit'
local llx = require 'llx'
local midi = require 'lua-midi'
local channel_module = require 'musica.channel'
local figure_module = require 'musica.figure'
local meter_module = require 'musica.meter'
local mode_module = require 'musica.mode'
local note_module = require 'musica.note'
local pitch_module = require 'musica.pitch'
local scale_module = require 'musica.scale'
local song_module = require 'musica.song'
local tempo_module = require 'musica.tempo'
local time_signature_module = require 'musica.time_signature'
local timeline_module = require 'musica.timeline'

local Figure = figure_module.Figure
local FigureInstance = channel_module.FigureInstance
local List = llx.List
local Note = note_module.Note
local Mode = mode_module.Mode
local Pitch = pitch_module.Pitch
local Scale = scale_module.Scale
local Song = song_module.Song
local Tempo = tempo_module.Tempo
local TimeSignature = time_signature_module.TimeSignature
local Timeline = timeline_module.Timeline
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

local piano = midi.instrument.acoustic_grand
local violin = midi.instrument.violin

local function meter_of(numerator, denominator)
  return meter_module.meter_from_time_signature(
    TimeSignature{numerator=numerator, denominator=denominator})
end

-- Every event of the tracks as {tick, event}, a track at a time.
local function absolute(track)
  local found = {}
  for tick, event in track:absolute_events() do
    table.insert(found, {tick=tick, event=event})
  end
  return found
end

-- A file with one track, from {tick, event} pairs.
local function file_of(...)
  local file = midi.MidiFile{ticks=480}
  for _, pairs_ in ipairs{...} do
    local entries = {}
    for i, pair in ipairs(pairs_) do
      entries[i] = {tick=pair[1], event=pair[2]}
    end
    file.tracks:insert(midi.Track.from_absolute(entries))
  end
  return file
end

local function on(channel, note)
  return midi.event.NoteBeginEvent(0, channel, note, 100)
end

local function off(channel, note)
  return midi.event.NoteEndEvent(0, channel, note, 0)
end

local function notes_of(channel)
  return channel.figure_instances[1].figure.notes
end

-- A Song with one channel playing the given notes from beat 0.
local function song_of(notes)
  local song = Song()
  local channel = song:make_channel(piano)
  channel.figure_instances:insert(
    FigureInstance(0, Figure{duration=8, notes=notes}))
  return song
end

-- The events of a class in a track.
local function events_of(track, class)
  local found = List{}
  for _, event in ipairs(track.events) do
    if event.class == class then found:insert(event) end
  end
  return found
end

-- The file read back after writing it.
local function written(midi_file)
  local path = os.tmpname()
  midi_file:write(path)
  local result = midi.MidiFile.read(path)
  os.remove(path)
  return result
end

describe('Song MIDI export', function()
  it('should export a note with its pitch, volume and timing', function()
    local file = song_of{Note{pitch=60, time=1, duration=2, volume=0.5}}
      :__tomidifile()
    expect(#file.tracks).to.be_equal_to(1)
    local track = file.tracks[1]
    local begin = events_of(track, midi.event.NoteBeginEvent)[1]
    local finish = events_of(track, midi.event.NoteEndEvent)[1]
    expect(begin.note_number).to.be_equal_to(60)
    expect(begin.velocity).to.be_equal_to(64)
    expect(begin.time_delta).to.be_equal_to(file.ticks)
    expect(finish.note_number).to.be_equal_to(60)
    expect(finish.time_delta).to.be_equal_to(2 * file.ticks)
  end)

  it('should end every track with an EndOfTrackEvent', function()
    local track = song_of{Note{pitch=60, duration=1}}:__tomidifile().tracks[1]
    expect(track.events[#track.events].class)
      .to.be_equal_to(midi.event.EndOfTrackEvent)
  end)

  it('should survive being written, read and imported', function()
    local notes = {
      Note{pitch=60, time=0, duration=1},
      Note{pitch=64, time=1, duration=0.5},
    }
    local song = Song{midi_file=written(song_of(notes):__tomidifile())}
    expect(#song.channels).to.be_equal_to(1)
    expect(song.channels[1].instrument).to.be_equal_to(piano)
    local imported = song.channels[1].figure_instances[1].figure.notes
    expect(#imported).to.be_equal_to(2)
    expect(imported[1]).to.be_equal_to(notes[1])
    expect(imported[2]).to.be_equal_to(notes[2])
  end)
end)

describe('Song MIDI note order', function()
  it('should end a repeated note before it begins again', function()
    local notes = {}
    for i = 0, 63 do
      notes[i + 1] = Note{pitch=60, time=i / 3, duration=1 / 3}
    end
    local sounding = 0
    for _, entry in ipairs(absolute(song_of(notes):__tomidifile().tracks[1])) do
      if entry.event.class == midi.event.NoteBeginEvent then
        sounding = sounding + 1
      elseif entry.event.class == midi.event.NoteEndEvent then
        sounding = sounding - 1
      end
      expect(sounding == 0 or sounding == 1).to.be_truthy()
    end
    expect(sounding).to.be_equal_to(0)
  end)

  it('should give a very short note some length', function()
    local events = absolute(
      song_of{Note{pitch=60, time=1, duration=0}}:__tomidifile().tracks[1])
    expect(events[2].event.class).to.be_equal_to(midi.event.NoteBeginEvent)
    expect(events[3].event.class).to.be_equal_to(midi.event.NoteEndEvent)
    expect(events[3].tick).to.be_equal_to(events[2].tick + 1)
  end)

  it('should keep the volume of an imported note', function()
    local notes = {}
    for velocity = 1, 127 do
      notes[velocity] = Note{pitch=60, time=velocity, duration=1,
                             volume=velocity / 127}
    end
    local track = song_of(notes):__tomidifile().tracks[1]
    for velocity, event in ipairs(
        events_of(track, midi.event.NoteBeginEvent)) do
      expect(event.velocity).to.be_equal_to(velocity)
    end
  end)
end)

describe('Song MIDI channels', function()
  local function channels_of(song)
    local numbers = List{}
    for i, track in ipairs(song:__tomidifile().tracks) do
      numbers[i] = events_of(track, midi.event.NoteBeginEvent)[1].channel
    end
    return numbers
  end

  local function add(song, instrument, args)
    song:make_channel(instrument, args).figure_instances:insert(
      FigureInstance(0, Figure{duration=1, notes={
        Note{pitch=60, duration=1}}}))
  end

  it('should leave the percussion channel to percussion', function()
    local song = Song()
    for i = 0, 10 do add(song, midi.instrument[i]) end
    add(song, nil, {percussion=true})
    expect(channels_of(song)).to.be_equal_to(
      List{0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 9})
  end)

  it('should use the MIDI channel asked for', function()
    local song = Song()
    add(song, piano)
    add(song, violin, {midi_channel=0})
    add(song, piano, {midi_channel=5})
    add(song, piano)
    expect(channels_of(song)).to.be_equal_to(List{1, 0, 5, 2})
  end)

  it('should share a channel between parts for one instrument', function()
    local song = Song()
    for _ = 1, 20 do add(song, violin) end
    local numbers = channels_of(song)
    expect(numbers[15]).to.be_equal_to(15)
    expect(numbers[16]).to.be_equal_to(0)
    expect(numbers[20]).to.be_equal_to(0)
  end)

  it('should raise when the instruments need too many', function()
    local song = Song()
    for i = 0, 15 do add(song, midi.instrument[i]) end
    expect(function() song:__tomidifile() end).to.throw()
  end)
end)

describe('Song MIDI import', function()
  it('should pair overlapping notes of one pitch in order', function()
    local song = Song{midi_file=file_of{
      {0, on(0, 60)}, {240, on(0, 60)}, {480, off(0, 60)}, {960, off(0, 60)}}}
    expect(notes_of(song.channels[1])).to.be_equal_to(List{
      Note{pitch=60, time=0, duration=1, volume=100 / 127},
      Note{pitch=60, time=0.5, duration=1.5, volume=100 / 127}})
  end)

  it('should recover from a missing end', function()
    local song = Song{midi_file=file_of{
      {0, on(9, 60)}, {480, on(9, 60)}, {960, off(9, 60)},
      {1920, on(9, 60)}, {2400, off(9, 60)}, {48000, on(9, 62)},
      {48480, off(9, 62)}}}
    local found = {}
    for i, note in ipairs(notes_of(song.channels[1])) do
      found[i] = string.format('%.0f %.0f', note.time, note.duration)
    end
    expect(table.concat(found, ', ')).to.be_equal_to('0 1, 1 1, 4 1, 100 1')
  end)

  it('should recover only from the first missing end on', function()
    local function lengths(...)
      local found = {}
      for i, note in ipairs(notes_of(
          Song{midi_file=file_of{...}}.channels[1])) do
        found[i] = string.format('%.0f %.0f', note.time, note.duration)
      end
      return table.concat(found, ', ')
    end
    expect(lengths({0, on(0, 60)}, {480, on(0, 60)}, {960, off(0, 60)},
                   {1440, off(0, 60)}, {4800, on(0, 60)}, {5280, on(0, 62)},
                   {5760, off(0, 62)}))
      .to.be_equal_to('0 2, 1 2, 10 2, 11 1')
    -- An end with no begin does not make up for a missing one.
    expect(lengths({0, off(0, 60)}, {480, on(0, 60)}, {1920, on(0, 60)},
                   {2400, off(0, 60)}))
      .to.be_equal_to('1 3, 4 1')
  end)

  it('should recover legato notes whose ends come late', function()
    local song = Song{midi_file=file_of{
      {0, on(0, 60)}, {480, on(0, 60)}, {480, off(0, 60)},
      {960, on(0, 60)}, {960, off(0, 60)}, {1440, on(0, 62)},
      {1920, off(0, 62)}}}
    local found = {}
    for i, note in ipairs(notes_of(song.channels[1])) do
      found[i] = string.format('%.0f %.0f', note.time, note.duration)
    end
    expect(table.concat(found, ', ')).to.be_equal_to('0 1, 1 1, 2 2, 3 1')
  end)

  it('should fit parts by instrument when turns do not', function()
    local song = Song()
    local function add(program, time)
      local channel = channel_module.Channel(midi.instrument[program])
      channel.figure_instances:insert(FigureInstance(time, Figure{duration=4,
        notes={Note{pitch=60, time=0, duration=4, volume=0.8}}}))
      song.channels:insert(channel)
    end
    for i = 1, 15 do add(i, 0) end
    add(2, 8)
    add(1, 0)
    expect(#Song{midi_file=song:__tomidifile()}.channels)
      .to.be_equal_to(17)
  end)

  it('should end a note at a velocity of 0', function()
    local song = Song{midi_file=file_of{
      {0, on(0, 60)}, {480, midi.event.NoteBeginEvent(0, 0, 60, 0)},
      {960, on(0, 62)}, {1440, off(0, 62)}}}
    local notes = notes_of(song.channels[1])
    expect(#notes).to.be_equal_to(2)
    expect(notes[1].duration).to.be_equal_to(1)
  end)

  it('should leave out a silent note', function()
    local song = song_of{
      Note{pitch=60, time=0, duration=2, volume=0},
      Note{pitch=60, time=1, duration=1, volume=0.8}}
    local back = Song{midi_file=song:__tomidifile()}
    expect(#notes_of(back.channels[1])).to.be_equal_to(1)
  end)

  it('should skip a meter of nothing', function()
    local song = Song{midi_file=file_of{
      {0, midi.event.TimeSignatureEvent(
        0, {numerator=0, denominator=4})},
      {0, on(0, 60)}, {480, off(0, 60)}}}
    expect(song.meter).to.be_nil()
  end)

  it('should share channels between parts that take turns', function()
    local song = Song()
    for i = 1, 20 do
      local channel = channel_module.Channel(midi.instrument[i])
      channel.figure_instances:insert(FigureInstance(0, Figure{duration=0,
        notes={Note{pitch=60, time=i, duration=1, volume=0.8},
               Note{pitch=62, time=i + 40, duration=1, volume=0.8}}}))
      song.channels:insert(channel)
    end
    local back = Song{midi_file=song:__tomidifile()}
    expect(#back.channels).to.be_equal_to(20)
    for _, channel in ipairs(back.channels) do
      local notes = notes_of(channel)
      expect(#notes).to.be_equal_to(2)
      expect(channel.instrument.value).to.be_equal_to(notes[1].time)
      expect(notes[2].time).to.be_equal_to(notes[1].time + 40)
    end
  end)

  it('should export a very slow tempo', function()
    local song = song_of{Note{pitch=60, time=0, duration=1, volume=0.8}}
    song.tempo = Tempo(1)
    local back = Song{midi_file=song:__tomidifile()}
    expect(back.tempo.bpm < 3.6).to.be_truthy()
  end)

  it('should ignore the end of a note that never began', function()
    local song = Song{midi_file=file_of{{0, off(0, 60)}, {10, on(0, 62)}}}
    expect(#song.channels).to.be_equal_to(1)
  end)

  it('should separate the MIDI channels of a track', function()
    local song = Song{midi_file=file_of{
      {0, midi.event.ProgramChangeEvent(0, 0, piano.value)},
      {0, midi.event.ProgramChangeEvent(0, 1, violin.value)},
      {0, on(0, 60)}, {0, on(1, 60)}, {0, on(9, 36)},
      {480, off(1, 60)}, {960, off(0, 60)}, {960, off(9, 36)}}}
    expect(#song.channels).to.be_equal_to(3)
    expect(song.channels[1].instrument).to.be_equal_to(piano)
    expect(notes_of(song.channels[1])[1].duration).to.be_equal_to(2)
    expect(song.channels[2].instrument).to.be_equal_to(violin)
    expect(notes_of(song.channels[2])[1].duration).to.be_equal_to(1)
    expect(song.channels[3].percussion).to.be_truthy()
    expect(song.channels[3].instrument).to.be_nil()
  end)

  it('should take a program change from another track', function()
    local song = Song{midi_file=file_of(
      {{0, midi.event.ProgramChangeEvent(0, 3, violin.value)}},
      {{0, on(3, 60)}, {480, off(3, 60)}})}
    expect(song.channels[1].instrument).to.be_equal_to(violin)
  end)

  it('should give every figure the length of the file', function()
    local song = Song{midi_file=file_of(
      {{0, on(0, 60)}, {480, off(0, 60)}},
      {{0, on(1, 60)}, {1920, off(1, 60)}})}
    local figure = song.channels[1].figure_instances[1].figure
    expect(figure.duration).to.be_equal_to(4)
    expect((figure * 2).notes[2].time).to.be_equal_to(4)
  end)
end)

describe('Song MIDI tempo, meter and key', function()
  local function round_trip(args)
    local song = song_of{Note{pitch=60, duration=1}}
    for name, value in pairs(args) do song[name] = value end
    return Song{midi_file=written(song:__tomidifile())}
  end

  it('should not add a track when there are none', function()
    local song = song_of{Note{pitch=60, duration=1}}
    expect(#song:__tomidifile().tracks).to.be_equal_to(1)
    local imported = round_trip{}
    expect(imported.tempo).to.be_nil()
    expect(imported.meter).to.be_nil()
    expect(imported.key).to.be_nil()
  end)

  it('should keep single values', function()
    local args = {tempo=Tempo(92.5), meter=meter_of(6, 8),
                  key=Scale{tonic=Pitch.e4, mode=Mode.minor}}
    local song = round_trip(args)
    expect(#song.channels).to.be_equal_to(1)
    expect(song.tempo).to.be_equal_to(args.tempo)
    expect(song.meter).to.be_equal_to(args.meter)
    expect(song.key).to.be_equal_to(args.key)
  end)

  it('should accept a TimeSignature as the meter', function()
    local song = round_trip{meter=TimeSignature{numerator=7, denominator=8}}
    expect(song.meter).to.be_equal_to(meter_of(7, 8))
  end)

  it('should keep changes', function()
    local args = {
      tempo=Timeline{{0, Tempo(120)}, {2.5, Tempo(133)}, {8, Tempo(60)}},
      meter=Timeline{{0, meter_of(4, 4)}, {8, meter_of(3, 4)}},
      key=Timeline{{4, Scale{tonic=Pitch.bflat4, mode=Mode.major}}},
    }
    local song = round_trip(args)
    expect(song.tempo).to.be_equal_to(args.tempo)
    expect(song.meter).to.be_equal_to(args.meter)
    expect(song.key).to.be_equal_to(args.key)
  end)

  it('should write a key with too many sharps as flats', function()
    local song = round_trip{key=Scale{tonic=Pitch.gsharp4, mode=Mode.major}}
    expect(song.key).to.be_equal_to(
      Scale{tonic=Pitch.aflat4, mode=Mode.major})
  end)
end)

describe('Songs and lua-midi 2', function()
  local musica = require 'musica'
  local midi = require 'lua-midi'
  local FigureInstance = musica.FigureInstance

  local function song_with(notes, args, channel_args)
    local song = musica.Song(args)
    song:make_channel(midi.instrument.violin, channel_args).figure_instances
      :insert(FigureInstance(0, musica.Figure{notes=notes}))
    return song
  end

  local function read_back(song)
    return musica.Song{
      midi_file=midi.MidiFile.from_bytes(song:__tomidifile():__tobytes())}
  end

  it('should keep the title and the names of parts', function()
    local song = read_back(song_with({{pitch=60, duration=1}},
      {title='Tune'}, {part_name='Violin I'}))
    expect(song.title).to.be_equal_to('Tune')
    expect(song.channels[1].part_name).to.be_equal_to('Violin I')
  end)

  it('should read files timed in frames', function()
    local file = midi.MidiFile{format=0, ticks=480, tracks={
      midi.Track.from_notes{midi.Note(0, 1000, 0, 60, 100)}}}
    file:set_smpte_timing(25, 40)
    -- 25 frames of 40 ticks are one second.
    local song = musica.Song{midi_file=file}
    expect(#song.channels[1].figure_instances[1].figure.notes)
      .to.be_equal_to(1)
    local note = song.channels[1].figure_instances[1].figure.notes[1]
    expect(math.abs(note.duration * 60 / song.tempo.bpm - 1) < 0.001)
      .to.be_truthy()
  end)

  it('should play the tracks of format 2 one after another', function()
    local function track(number)
      return midi.Track.from_notes{midi.Note(0, 480, 0, number, 100)}
    end
    local song = musica.Song{midi_file=midi.MidiFile{
      format=2, ticks=480, tracks={track(60), track(62)}}}
    local times = {}
    for _, channel in ipairs(song.channels) do
      for _, note in ipairs(channel.figure_instances[1].figure.notes) do
        times[note.pitch] = note.time
      end
    end
    expect(times[60]).to.be_equal_to(0)
    expect(times[62]).to.be_equal_to(1)
  end)

  it('should not carry an instrument from one track of format 2 to the next',
      function()
    local first = midi.Track.from_notes{midi.Note(0, 480, 0, 60, 100)}
    table.insert(first.events, 1, midi.event.ProgramChangeEvent(0, 0, 40))
    local file = midi.MidiFile{format=2, ticks=480, tracks={first,
      midi.Track.from_notes{midi.Note(0, 480, 0, 62, 100)}}}
    file.tracks[2]:set_name('Second')
    local before = file:__tobytes()
    local song = musica.Song{midi_file=file}
    expect(#song.channels).to.be_equal_to(2)
    expect(song.channels[2].instrument).to.be_equal_to(
      midi.instrument.acoustic_grand)
    expect(song.title).to.be_nil()
    expect(file:__tobytes()).to.be_equal_to(before)
  end)

  it('should join the parts of format 2 that play one instrument', function()
    local tracks = {}
    for i = 1, 3 do
      tracks[i] = midi.Track.from_notes{midi.Note(0, 480, 0, 58 + 2 * i, 100)}
    end
    local song = musica.Song{
      midi_file=midi.MidiFile{format=2, ticks=480, tracks=tracks}}
    expect(#song.channels).to.be_equal_to(1)
    expect(#song.channels[1].figure_instances[1].figure.notes)
      .to.be_equal_to(3)
  end)

  it('should keep names of parts whatever the title is', function()
    local file = song_with({{pitch=60, duration=1}},
      {title='Tune'}, {part_name='Violin I'}):__tomidifile()
    local song = musica.Song{title='Mine', midi_file=file}
    expect(song.title).to.be_equal_to('Mine')
    expect(song.channels[1].part_name).to.be_equal_to('Violin I')
  end)

  it('should not take the name of a silent part for the title', function()
    local song = musica.Song()
    song:make_channel(midi.instrument.flute, {part_name='Flute'})
    song:make_channel(midi.instrument.oboe, {part_name='Oboe'})
      .figure_instances:insert(FigureInstance(0,
        musica.Figure{duration=1, notes={{pitch=60, duration=1}}}))
    song = read_back(song)
    expect(song.title).to.be_nil()
    expect(song.channels[1].part_name).to.be_equal_to('Oboe')
  end)

  it('should write names that are numbers', function()
    local song = read_back(song_with({{pitch=60, duration=1}},
      {title=1984}, {part_name=1}))
    expect(song.title).to.be_equal_to('1984')
    expect(song.channels[1].part_name).to.be_equal_to('1')
  end)

  it('should allow what is not heard, and what rounds to the start', function()
    local file = song_with{{pitch=200, duration=1, volume=0},
      {pitch=60, time=-0.0001, duration=1}}:__tomidifile()
    expect(#file.tracks[1]:get_notes()).to.be_equal_to(1)
  end)

  it('should play articulations', function()
    local note = read_back(song_with{{pitch=60, duration=1,
      articulation=musica.Articulation.staccato}}).channels[1]
      .figure_instances[1].figure.notes[1]
    expect(note.duration).to.be_equal_to(0.5)
  end)

  it('should write a pickup as a short measure', function()
    local song = song_with({{pitch=60, duration=7}},
      {pickup=1, meter=musica.waltz_time})
    local map = song:__tomidifile():get_measure_map()
    expect(map:position_to_tick(2)).to.be_equal_to(480)
    expect(map:position_to_tick(3)).to.be_equal_to(480 * 4)
  end)

  it('should keep a meter that starts within the pickup', function()
    local song = song_with({{pitch=60, duration=8}}, {pickup=1,
      meter=musica.Timeline{{0, musica.common_time}, {0.5, musica.waltz_time}}})
    local map = song:__tomidifile():get_measure_map()
    expect(map:position_to_tick(3)).to.be_equal_to(480 * 4)
    song.pickup = 0
    expect(#song:__tomidifile().tracks).to.be_equal_to(2)
  end)

  it('should know how long it lasts', function()
    local song = song_with({{pitch=60, duration=8}},
      {tempo=musica.Timeline{{0, musica.Tempo(60)}, {4, musica.Tempo(120)}}})
    expect(song:duration()).to.be_equal_to(8)
    expect(song:seconds()).to.be_equal_to(6)
  end)

  it('should cut volumes to what MIDI has', function()
    local note = read_back(song_with{{pitch=60, duration=1, volume=1.3}})
      .channels[1].figure_instances[1].figure.notes[1]
    expect(note.volume).to.be_equal_to(1)
  end)

  it('should name notes that MIDI does not have', function()
    for _, note in ipairs{{pitch=130, duration=1},
                          {pitch=60, time=-1, duration=1}} do
      local ok, message = pcall(function()
        return song_with({note}):__tomidifile()
      end)
      expect(ok).to.be_equal_to(false)
      expect(message:find('MIDI export', 1, true)).to_not.be_nil()
    end
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
