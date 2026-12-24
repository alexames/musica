local unit = require 'llx.unit'
local llx = require 'llx'
local midi = require 'lua-midi'
local channel_module = require 'musica.channel'
local figure_module = require 'musica.figure'
local note_module = require 'musica.note'
local song_module = require 'musica.song'

local Figure = figure_module.Figure
local FigureInstance = channel_module.FigureInstance
local List = llx.List
local Note = note_module.Note
local Song = song_module.Song
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

local piano = midi.instrument.acoustic_grand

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
    expect(begin.velocity).to.be_equal_to(63)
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

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
