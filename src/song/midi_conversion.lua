-- Copyright 2026 Alexander Ames <Alexander.Ames@gmail.com>

--- Conversion between Song objects and MIDI files.
-- @module musica.midi_conversion

local articulation = require 'musica.articulation'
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
local perform_note = articulation.perform_note
local timeline_of = timeline_module.timeline_of
local tointeger = llx.tointeger

local MIDI_VOLUME_MAX = 127

-- Every General MIDI player plays this channel (the tenth) as drums.
local PERCUSSION_CHANNEL = 9
local CHANNEL_COUNT = 16

-- The longest beat, in microseconds, that fits in a tempo event.
local MAXIMUM_BEAT = 0xFFFFFF

-- Divides evenly by 3 and 5, so that triplets and quintuplets are exact.
local TICKS_PER_BEAT = 480

-- An imported note is at least this long, in beats.
local MINIMUM_DURATION = 0.0625

local function program_of(channel)
  return channel.instrument and channel.instrument.value or 0
end

local function to_tick(beats)
  return math.floor(beats * TICKS_PER_BEAT + 0.5)
end

--- When the notes of a Channel sound.
-- @return A table of {start=ticks, finish=ticks} in time order, none of which
-- overlap
local function busy_spans(channel)
  local notes = {}
  for _, figure_instance in ipairs(channel.figure_instances) do
    for _, note in figure_instance:time_adjusted_notes() do
      local start = to_tick(note.time)
      table.insert(notes, {
        start = start, finish = math.max(to_tick(note:finish()), start + 1)})
    end
  end
  table.sort(notes, function(a, b) return a.start < b.start end)
  local spans = {}
  for _, note in ipairs(notes) do
    local last = spans[#spans]
    if last and note.start < last.finish then
      last.finish = math.max(last.finish, note.finish)
    else
      table.insert(spans, note)
    end
  end
  return spans
end

local function overlaps(a, b)
  local i, j = 1, 1
  while a[i] and b[j] do
    if a[i].finish <= b[j].start then
      i = i + 1
    elseif b[j].finish <= a[i].start then
      j = j + 1
    else
      return true
    end
  end
  return false
end

--- Choose the MIDI channel of each Channel of a Song.
-- When there are too many, parts that never sound together share one.
-- @return A table from the index of a Channel to a number from 0 to 15
-- @return A table from the index of a Channel that shares its number to the
-- ticks at which its program must be chosen again
local function assign_midi_channels(channels)
  local assigned = {}
  local taken = {[PERCUSSION_CHANNEL] = true}
  local waiting = {}
  for i, channel in ipairs(channels) do
    local number = channel.midi_channel
      or channel.percussion and PERCUSSION_CHANNEL
    if number then
      assigned[i] = number
      taken[number] = true
    else
      table.insert(waiting, i)
    end
  end
  local free = {}
  for number = 0, CHANNEL_COUNT - 1 do
    if not taken[number] then table.insert(free, number) end
  end
  if #waiting <= #free then
    for position, i in ipairs(waiting) do assigned[i] = free[position] end
    return assigned, {}
  end

  local spans = {}
  for _, i in ipairs(waiting) do spans[i] = busy_spans(channels[i]) end
  local function fits(group, i)
    for _, other in ipairs(group) do
      if overlaps(spans[i], spans[other]) then return false end
    end
    return true
  end
  local function same_program(group, i)
    for _, other in ipairs(group) do
      if program_of(channels[other]) ~= program_of(channels[i]) then
        return false
      end
    end
    return true
  end
  -- @return A table whose nth item lists the parts on free[n], or nil
  local function make_groups(first_choice, second_choice)
    local groups = {}
    local function find_group(i, accepts)
      for position, group in ipairs(groups) do
        if accepts(group, i) then return position end
      end
      return nil
    end
    for _, i in ipairs(waiting) do
      local position = #groups < #free and #groups + 1
        or find_group(i, first_choice) or find_group(i, second_choice)
      if not position then return nil end
      groups[position] = groups[position] or {}
      table.insert(groups[position], i)
    end
    return groups
  end
  -- Parts that never overlap cannot cut each other's notes off, but parts for
  -- one instrument may be all that fits.
  local groups = make_groups(fits, same_program)
    or make_groups(same_program, fits)
  if not groups then
    error('MIDI export: the parts need more than 16 MIDI channels', 0)
  end
  for position, group in ipairs(groups) do
    for _, i in ipairs(group) do assigned[i] = free[position] end
  end

  local program_ticks = {}
  for _, group in ipairs(groups) do
    if not same_program(group, group[1]) then
      local starts = {}
      for _, i in ipairs(group) do
        program_ticks[i] = {}
        for _, span in ipairs(spans[i]) do
          table.insert(starts, {tick = span.start, part = i})
        end
      end
      table.sort(starts, function(a, b) return a.tick < b.tick end)
      local current
      for _, start in ipairs(starts) do
        if start.part ~= current then
          table.insert(program_ticks[start.part], start.tick)
          current = start.part
        end
      end
    end
  end
  return assigned, program_ticks
end

--- The meters of a Song, with a short measure for its pickup.
local function meters_with_pickup(song)
  local meters = timeline_of(song.meter)
  if not song.pickup or song.pickup == 0 then return meters end
  local first = meters:at(0) or time_signature_module.common_time
  local result = timeline_module.Timeline{
    {0, first:time_signature():shortened(song.pickup)},
    {song.pickup, meters:at(song.pickup) or first},
  }
  for time, meter in meters:changes() do
    if time >= song.pickup then result:set(time, meter) end
  end
  return result
end

--- Make the track that holds the title, tempo, meter and key of a Song.
-- @return A Track, or nil when the Song has none of them
local function make_conductor_track(song)
  local entries = {}
  local function add(changes, make_event)
    for time, value in timeline_of(changes):changes() do
      table.insert(entries, {tick = to_tick(time), event = make_event(value)})
    end
  end
  if song.title then
    table.insert(entries, {
      tick = 0, event = midi.event.SequenceNameEvent(0, tostring(song.title))})
  end
  add(meters_with_pickup(song), function(meter)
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
      math.min(math.floor(60000000 / tempo.bpm + 0.5), MAXIMUM_BEAT))
  end)
  if #entries == 0 then return nil end
  return midi.Track.from_absolute(entries)
end

--- Make the track of one Channel.
-- @param[opt] program_ticks When to choose its program, if not at the start
local function make_track(channel, midi_channel, program_ticks)
  -- At one tick notes end before others begin, so that a repeated note is not
  -- cut off by the end of the last one.
  local begins, ends = {}, {}
  local finish = 0
  for _, figure_instance in ipairs(channel.figure_instances) do
    finish = math.max(finish,
      figure_instance.time + (figure_instance.figure.duration or 0))
    for _, note in figure_instance:time_adjusted_notes() do
      note = perform_note(note)
      local number = tointeger(note.pitch)
      local volume = math.min(math.max(note.volume, 0), 1)
      local velocity = math.floor(volume * MIDI_VOLUME_MAX + 0.5)
      -- A velocity of 0 would end a note, so silent notes are left out.
      if velocity > 0 then
        if number < 0 or number > 127 then
          error(compat.format('MIDI export: %s is not a note that MIDI has',
            note.pitch), 0)
        end
        local tick = to_tick(note.time)
        if tick < 0 then
          error('MIDI export: a note starts before the song does', 0)
        end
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
  if channel.part_name then
    table.insert(entries, {tick = 0,
      event = midi.event.SequenceNameEvent(
        0, tostring(channel.part_name))})
  end
  if not program_ticks then
    program_ticks = channel.instrument and {0} or {}
  end
  for _, tick in ipairs(program_ticks) do
    table.insert(entries, {tick = tick, event = midi.event.ProgramChangeEvent(
      0, midi_channel, program_of(channel))})
  end
  -- from_absolute keeps events at one tick in the order given.
  for _, entry in ipairs(ends) do table.insert(entries, entry) end
  for _, entry in ipairs(begins) do table.insert(entries, entry) end
  table.insert(entries, {tick = to_tick(finish),
                         event = midi.event.EndOfTrackEvent(0, {})})
  return midi.Track.from_absolute(entries), #begins > 0
end

--- Convert a Song to a MIDI file.
-- When the Song has a tempo, meter or key, they go in a track of their own
-- before those of the channels. Titles and the names of parts become the names
-- of tracks. Notes are played as their articulations say.
-- @tparam Song song
-- @treturn MidiFile
function song_to_midi_file(song)
  local midi_file = midi.MidiFile{ticks = TICKS_PER_BEAT}
  local conductor_track = make_conductor_track(song)
  if conductor_track then midi_file.tracks:insert(conductor_track) end
  local midi_channels, program_ticks = assign_midi_channels(song.channels)
  for i, channel in ipairs(song.channels) do
    local track, has_notes =
      make_track(channel, midi_channels[i], program_ticks[i])
    if i == 1 and not conductor_track and channel.part_name
        and not has_notes then
      -- A first track without notes gives its name to the song. This one's is
      -- that of a part.
      midi_file.tracks:insert(midi.Track.from_absolute{
        {tick = 0, event = midi.event.EndOfTrackEvent(0, {})}})
    end
    midi_file.tracks:insert(track)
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

--- Whether an event begins a note, and whether it ends one.
local function note_role(event)
  local begins = isinstance(event, midi.event.NoteBeginEvent)
  if begins and event.velocity > 0 then return true, false end
  return false, begins or isinstance(event, midi.event.NoteEndEvent)
end

local function note_key_of(entry)
  return compat.format('%d %d %d', entry.track, entry.event.channel,
                       entry.event.note_number)
end

--- Find where the notes of each pitch stop having an end each.
-- @return A table from the key of a note to the position in `entries` after
-- which ends are missing, for those that miss any
local function find_missing_ends(entries)
  local sounding, silent_at = {}, {}
  for position, entry in ipairs(entries) do
    local begins, ends = note_role(entry.event)
    if begins or ends then
      local key = note_key_of(entry)
      -- The end of a note that never began does not count.
      local count = math.max((sounding[key] or 0) + (begins and 1 or -1), 0)
      sounding[key] = count
      if count == 0 then silent_at[key] = position end
    end
  end
  local result = {}
  for key, count in pairs(sounding) do
    if count > 0 then result[key] = silent_at[key] or 0 end
  end
  return result
end

--- Return the value of a Timeline that has only one, or the Timeline.
local function simplify(timeline)
  local count = compat.len(timeline)
  if count == 0 then return nil end
  if count == 1 and timeline:at(0) ~= nil then return timeline:at(0) end
  return timeline
end

--- Return a track that starts with the instrument that MIDI starts with, on
-- each MIDI channel that it plays. A drum kit stays, since no program stands
-- for not having chosen one.
local function with_first_program(track)
  local events, is_seen = {}, {}
  for _, event in ipairs(track.events) do
    if isinstance(event, midi.event.NoteBeginEvent)
        and event.channel ~= PERCUSSION_CHANNEL
        and not is_seen[event.channel] then
      is_seen[event.channel] = true
      table.insert(events,
        midi.event.ProgramChangeEvent(0, event.channel, 0))
    end
  end
  for _, event in ipairs(track.events) do table.insert(events, event) end
  return midi.Track(events)
end

--- Return a file whose tracks play together, in ticks per beat, and the name
-- of the first of its pieces if they were several.
local function as_one_piece(midi_file)
  if midi_file:is_smpte() then midi_file = midi_file:to_ticks_per_quarter() end
  local title
  if midi_file.format == 2 and #midi_file.tracks > 0 then
    -- Its tracks are pieces of their own, to be played one after another.
    title = midi_file.tracks[1]:get_name() or ''
    local pieces = {}
    for i, track in ipairs(midi_file.tracks) do
      if i > 1 then track = with_first_program(track) end
      pieces[i] = midi.MidiFile{format = 0, ticks = midi_file.ticks,
                                tracks = {track}}
    end
    midi_file = midi.MidiFile.concatenate(pieces)
  end
  return midi_file, title
end

--- Take the title of a Song and the names of its parts from those of tracks.
-- In a file with several tracks, the first gives the title if it has no notes.
-- @param[opt] title The title, if it is known; the tracks then have no names
-- of parts
local function read_names(midi_file, parts, title)
  if title then return title ~= '' and title or nil end
  local has_notes = {}
  for _, part in ipairs(parts) do has_notes[part.track] = true end
  for i, track in ipairs(midi_file.tracks) do
    local name = track:get_name()
    if name == '' then name = nil end
    if i == 1 and (midi_file.format == 0 or not has_notes[1]) then
      title = name
    else
      for _, part in ipairs(parts) do
        if part.track == i then part.name = name end
      end
    end
  end
  return title
end

--- Add the contents of a MIDI file to a Song.
-- There is a Channel for each instrument on each MIDI channel of each track,
-- with one Figure as long as the file.
-- @tparam Song song
-- @tparam MidiFile midi_file
function add_midi_file_to_song(song, midi_file)
  local piece_title
  midi_file, piece_title = as_one_piece(midi_file)
  local entries, track_ends = gather_events(midi_file)
  local missing_ends = find_missing_ends(entries)
  local parts, part_by_key = {}, {}
  local programs = {}
  -- The notes sounding, oldest first, by track, MIDI channel and number.
  local sounding = {}
  -- While recovering from a missing end: how many notes a new one ended, and
  -- when.
  local cut = {}
  local tempo, meter, key =
    timeline_of(nil), timeline_of(nil), timeline_of(nil)

  local function part_of(track, midi_channel)
    -- MIDI starts with program 0. A drum kit that is not chosen has none.
    local program = programs[midi_channel]
      or midi_channel ~= PERCUSSION_CHANNEL and 0 or nil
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

  for position, entry in ipairs(entries) do
    local event = entry.event
    local time = entry.tick / midi_file.ticks
    local begins, ends = note_role(event)
    if begins or ends then
      local note_key = note_key_of(entry)
      local notes = sounding[note_key] or {}
      sounding[note_key] = notes
      if begins then
        local missing_after = missing_ends[note_key]
        if missing_after and position > missing_after then
          -- Ends are missing, so pairing them in order would go wrong from the
          -- first gap on. The new note ends the ones before it.
          cut[note_key] = {tick = entry.tick, count = #notes}
          for i = #notes, 1, -1 do table.remove(notes).finish = time end
        end
        local note = {
          -- A number: MIDI does not say how a pitch is spelled.
          pitch = event.note_number,
          time = time,
          volume = event.velocity / MIDI_VOLUME_MAX,
          finish = track_ends[entry.track] / midi_file.ticks,
        }
        table.insert(part_of(entry.track, event.channel).notes, note)
        table.insert(notes, note)
      elseif cut[note_key] and cut[note_key].tick == entry.tick
          and cut[note_key].count > 0 then
        -- In legato playing an end can follow the next note's beginning. It is
        -- for the note that has been ended, not for the new one.
        cut[note_key].count = cut[note_key].count - 1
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
  local title = read_names(midi_file, parts, piece_title)
  song.title = song.title or title
  for _, part in ipairs(parts) do
    local percussion = part.midi_channel == PERCUSSION_CHANNEL
    local program = part.program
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
                            {percussion = percussion, part_name = part.name})
    channel.figure_instances:insert(FigureInstance(0, figure))
    song.channels:insert(channel)
  end
  song.tempo = song.tempo or simplify(tempo)
  song.meter = song.meter or simplify(meter)
  song.key = song.key or simplify(key)
end

return _M
