-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Conversion between Song objects and MIDI files.
-- @module musica.midi_conversion

local channel_module = require 'musica.channel'
local figure_module = require 'musica.figure'
local key_signature = require 'musica.key_signature'
local llx = require 'llx'
local compat = require 'llx.compat'
local meter_module = require 'musica.meter'
local midi = require 'lua-midi'
local note_module = require 'musica.note'
local tempo_module = require 'musica.tempo'
local time_signature_module = require 'musica.time_signature'
local timeline_module = require 'musica.timeline'

local _ENV, _M = llx.environment.create_module_environment()

local Channel = channel_module.Channel
local Figure = figure_module.Figure
local FigureInstance = channel_module.FigureInstance
local Note = note_module.Note
local Tempo = tempo_module.Tempo
local TimeSignature = time_signature_module.TimeSignature
local isinstance = llx.isinstance
local timeline_of = timeline_module.timeline_of
local tointeger = llx.tointeger

local MIDI_VOLUME_MAX = 127

-- Every General MIDI player plays this channel (the tenth) as drums.
local PERCUSSION_CHANNEL = 9
local CHANNEL_COUNT = 16

-- Divides evenly by 3 and 5, so that triplets and quintuplets are exact.
local TICKS_PER_BEAT = 480

-- An imported note is at least this long, in beats.
local MINIMUM_DURATION = 0.0625

--- Choose the MIDI channel of each Channel of a Song.
-- @return A table from the index of a Channel to a number from 0 to 15
local function assign_midi_channels(channels)
  local assigned = {}
  local taken = {[PERCUSSION_CHANNEL] = true}
  for i, channel in ipairs(channels) do
    local number = channel.midi_channel
      or channel.percussion and PERCUSSION_CHANNEL
    if number then
      assigned[i] = number
      taken[number] = true
    end
  end
  local by_instrument = {}
  local next_free = 0
  for i, channel in ipairs(channels) do
    if not assigned[i] then
      while taken[next_free] do next_free = next_free + 1 end
      local program = channel.instrument and channel.instrument.value or 0
      if next_free < CHANNEL_COUNT then
        assigned[i] = next_free
        by_instrument[program] = by_instrument[program] or next_free
        next_free = next_free + 1
      elseif by_instrument[program] then
        -- Parts for one instrument can share.
        assigned[i] = by_instrument[program]
      else
        error('MIDI export: the parts need more than 16 MIDI channels', 0)
      end
    end
  end
  return assigned
end

local function to_tick(beats)
  return math.floor(beats * TICKS_PER_BEAT + 0.5)
end

--- Make the track that holds the tempo, meter and key of a Song.
-- @return A Track, or nil when the Song has none of them
local function make_conductor_track(song)
  local entries = {}
  local function add(changes, make_event)
    for time, value in timeline_of(changes):changes() do
      table.insert(entries, {tick = to_tick(time), event = make_event(value)})
    end
  end
  add(song.meter, function(meter)
    local signature = meter:time_signature()
    return midi.event.TimeSignatureEvent(0, {
      numerator = signature.numerator,
      denominator = signature.denominator,
    })
  end)
  add(song.key, function(key)
    local sharps, mode = key_signature.key_signature_of(key)
    -- MIDI has up to seven; G sharp major becomes A flat major.
    while sharps > 7 do sharps = sharps - 12 end
    while sharps < -7 do sharps = sharps + 12 end
    return midi.event.KeySignatureEvent(0, {
      sharps_flats = sharps,
      is_minor = mode == 'minor',
    })
  end)
  add(song.tempo, function(tempo)
    return midi.event.SetTempoEvent(0,
      math.floor(60000000 / tempo.bpm + 0.5))
  end)
  if #entries == 0 then return nil end
  return midi.Track.from_absolute(entries)
end

--- Make the track of one Channel.
local function make_track(channel, midi_channel)
  -- At one tick notes end before others begin, so that a repeated note is not
  -- cut off by the end of the last one.
  local begins, ends = {}, {}
  local finish = 0
  for _, figure_instance in ipairs(channel.figure_instances) do
    finish = math.max(finish,
      figure_instance.time + (figure_instance.figure.duration or 0))
    for _, note in figure_instance:time_adjusted_notes() do
      local number = tointeger(note.pitch)
      local velocity = math.floor(note.volume * MIDI_VOLUME_MAX + 0.5)
      -- A velocity of 0 would end a note, so silent notes are left out.
      if velocity > 0 then
        local tick = to_tick(note.time)
        table.insert(begins, {tick = tick,
          event = midi.event.NoteBeginEvent(
            0, midi_channel, number, velocity)})
        table.insert(ends, {
          tick = math.max(to_tick(note:finish()), tick + 1),
          event = midi.event.NoteEndEvent(
            0, midi_channel, number, velocity)})
      end
    end
  end

  local entries = {}
  if channel.instrument then
    table.insert(entries, {tick = 0, event = midi.event.ProgramChangeEvent(
      0, midi_channel, channel.instrument.value)})
  end
  -- from_absolute keeps events at one tick in the order given.
  for _, entry in ipairs(ends) do table.insert(entries, entry) end
  for _, entry in ipairs(begins) do table.insert(entries, entry) end
  table.insert(entries, {tick = to_tick(finish),
                         event = midi.event.EndOfTrackEvent(0, {})})
  return midi.Track.from_absolute(entries)
end

--- Convert a Song to a MIDI file.
-- When the Song has a tempo, meter or key, they go in a track of their own
-- before those of the channels.
-- @tparam Song song
-- @treturn MidiFile
function song_to_midi_file(song)
  local midi_file = midi.MidiFile{ticks = TICKS_PER_BEAT}
  local conductor_track = make_conductor_track(song)
  if conductor_track then midi_file.tracks:insert(conductor_track) end
  local midi_channels = assign_midi_channels(song.channels)
  for i, channel in ipairs(song.channels) do
    midi_file.tracks:insert(make_track(channel, midi_channels[i]))
  end
  return midi_file
end

--- Put the events of every track in order of time.
-- @return A table of {tick, track, order, event}, and the last tick of each
-- track
local function gather_events(midi_file)
  local entries, track_ends = {}, {}
  for track_index, track in ipairs(midi_file.tracks) do
    track_ends[track_index] = 0
    for tick, event in track:absolute_events() do
      track_ends[track_index] = tick
      table.insert(entries, {tick = tick, track = track_index,
                             order = #entries, event = event})
    end
  end
  table.sort(entries, function(a, b)
    if a.tick ~= b.tick then return a.tick < b.tick end
    return a.order < b.order
  end)
  return entries, track_ends
end

--- Return the value of a Timeline that has only one, or the Timeline.
local function simplify(timeline)
  local count = compat.len(timeline)
  if count == 0 then return nil end
  if count == 1 and timeline:at(0) ~= nil then return timeline:at(0) end
  return timeline
end

--- Add the contents of a MIDI file to a Song.
-- There is a Channel for each instrument on each MIDI channel of each track,
-- with one Figure as long as the file.
-- @tparam Song song
-- @tparam MidiFile midi_file
function add_midi_file_to_song(song, midi_file)
  local entries, track_ends = gather_events(midi_file)
  local parts, part_by_key = {}, {}
  local programs = {}
  -- The notes sounding, oldest first, by track, MIDI channel and number.
  local sounding = {}
  local tempo, meter, key =
    timeline_of(nil), timeline_of(nil), timeline_of(nil)

  local function part_of(track, midi_channel)
    local program = programs[midi_channel]
    local part_key = compat.format('%d %d %d', track, midi_channel,
                                   program or -1)
    local part = part_by_key[part_key]
    if not part then
      part = {track = track, order = #parts, notes = {},
              midi_channel = midi_channel, program = program}
      part_by_key[part_key] = part
      table.insert(parts, part)
    end
    return part
  end

  -- Records a change, unless the value is the one already in force.
  local function change(timeline, time, value)
    if timeline:at(time) ~= value then timeline:set(time, value) end
  end

  for _, entry in ipairs(entries) do
    local event = entry.event
    local time = entry.tick / midi_file.ticks
    local begins = isinstance(event, midi.event.NoteBeginEvent)
    if begins or isinstance(event, midi.event.NoteEndEvent) then
      local note_key = compat.format('%d %d %d', entry.track, event.channel,
                                     event.note_number)
      local notes = sounding[note_key] or {}
      sounding[note_key] = notes
      if begins and event.velocity > 0 then
        local note = {
          -- A number: MIDI does not say how a pitch is spelled.
          pitch = event.note_number,
          time = time,
          volume = event.velocity / MIDI_VOLUME_MAX,
          finish = track_ends[entry.track] / midi_file.ticks,
        }
        table.insert(part_of(entry.track, event.channel).notes, note)
        table.insert(notes, note)
      elseif notes[1] then
        -- Two notes of one pitch end in the order they began.
        table.remove(notes, 1).finish = time
      end
    elseif isinstance(event, midi.event.ProgramChangeEvent) then
      programs[event.channel] = tointeger(event.new_program_number)
    elseif isinstance(event, midi.event.SetTempoEvent) then
      -- MIDI rounds the length of a beat; undo that to a thousandth of a BPM.
      change(tempo, time,
             Tempo(math.floor(event:get_bpm() * 1000 + 0.5) / 1000))
    elseif isinstance(event, midi.event.TimeSignatureEvent) then
      if event.numerator > 0 then
        change(meter, time, meter_module.meter_from_time_signature(
          TimeSignature{numerator = event.numerator,
                        denominator = event.denominator}))
      end
    elseif isinstance(event, midi.event.KeySignatureEvent) then
      change(key, time, key_signature.scale_of_key_signature(
        event.sharps_flats, event.is_minor))
    end
  end

  local duration = 0
  for _, track_end in ipairs(track_ends) do
    duration = math.max(duration, track_end / midi_file.ticks)
  end
  table.sort(parts, function(a, b)
    if a.track ~= b.track then return a.track < b.track end
    return a.order < b.order
  end)
  for _, part in ipairs(parts) do
    local percussion = part.midi_channel == PERCUSSION_CHANNEL
    local program = part.program or not percussion and 0 or nil
    local figure = Figure{duration = duration}
    for _, note in ipairs(part.notes) do
      figure.notes:insert(Note{
        pitch = note.pitch,
        time = note.time,
        duration = math.max(note.finish - note.time, MINIMUM_DURATION),
        volume = note.volume,
      })
    end
    local channel = Channel(program and midi.instrument[program],
                            {percussion = percussion})
    channel.figure_instances:insert(FigureInstance(0, figure))
    song.channels:insert(channel)
  end
  song.tempo = song.tempo or simplify(tempo)
  song.meter = song.meter or simplify(meter)
  song.key = song.key or simplify(key)
end

return _M
