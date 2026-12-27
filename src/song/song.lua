-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Songs, and their conversion to MIDI and LilyPond.
-- @module musica.song

local beat = require 'musica.beat'
local channel = require 'musica.channel'
local lilypond = require 'musica.lilypond'
local llx = require 'llx'
local midi_conversion = require 'musica.midi_conversion'
local tempo_module = require 'musica.tempo'
local timeline_module = require 'musica.timeline'
local tostringf_module = require 'llx.tostringf'

local _ENV, _M = llx.environment.create_module_environment()

local Channel = channel.Channel
local class = llx.class
local exact_beats = beat.exact_beats
local Tempo = tempo_module.Tempo
local timeline_of = timeline_module.timeline_of
local tostringf = tostringf_module.tostringf
local styles = tostringf_module.styles

-- Should we annotate which section you're in?
--   * Introduction https://en.wikipedia.org/wiki/Introduction_(music)
--   * Exposition https://en.wikipedia.org/wiki/Exposition_(music)
--   * Recapitulation https://en.wikipedia.org/wiki/Recapitulation_(music)
--   * Verse https://en.wikipedia.org/wiki/Verse%E2%80%93chorus_form
--   * Chorus https://en.wikipedia.org/wiki/Verse%E2%80%93chorus_form
--   * Refrain https://en.wikipedia.org/wiki/Refrain
--   * Conclusion https://en.wikipedia.org/wiki/Conclusion_(music)
--   * Coda https://en.wikipedia.org/wiki/Coda_(music)
--   * Bridge https://en.wikipedia.org/wiki/Bridge_(music)

--- A piece of music: channels, and what is needed to print or play them.
-- `tempo` is a Tempo, `meter` a Meter or TimeSignature, and `key` a Scale. Each
-- may instead be a Timeline of them, when it changes during the song.
--
-- `pickup` is the length in beats of a short first measure, if there is one. It
-- must be a length that a time signature can have, at most a whole measure.
-- `harmony` is a Progression, or a Timeline of chords, whose symbols sheet
-- music shows above the staves. The part of a transposing instrument has them
-- transposed.
Song = class 'Song' {
  __init = function(self, args)
    self.channels = args and args.channels or llx.List{}
    -- Metadata for sheet music
    self.title = args and args.title or nil
    self.subtitle = args and args.subtitle or nil
    self.composer = args and args.composer or nil
    self.arranger = args and args.arranger or nil
    self.opus = args and args.opus or nil
    self.dedication = args and args.dedication or nil
    self.copyright = args and args.copyright or nil
    -- Each may be a Timeline, when it changes during the song.
    self.tempo = args and args.tempo or nil
    self.meter = args and args.meter or nil
    self.key = args and args.key or nil
    self.pickup = args and args.pickup or nil
    self.harmony = args and args.harmony or nil
    if args and args.midi_file then
      midi_conversion.add_midi_file_to_song(self, args.midi_file)
    end
  end,

  --- Adds a Channel to the Song.
  -- @param instrument An instrument from lua-midi
  -- @tparam[opt] table args As for Channel
  -- @treturn Channel
  make_channel = function(self, instrument, args)
    local channel = Channel(instrument, args)
    self.channels:insert(channel)
    return channel
  end,

  --- Length of the song in beats: until the last figure or note ends.
  -- @treturn number
  duration = function(self)
    local finish = 0
    for _, channel in ipairs(self.channels) do
      for _, instance in ipairs(channel.figure_instances) do
        finish = math.max(finish,
          instance.time + (instance.figure.duration or 0))
        for _, note in instance:time_adjusted_notes() do
          finish = math.max(finish, note:finish())
        end
      end
    end
    return exact_beats(finish)
  end,

  --- Length of the song in seconds, as its tempos say. Without any it is 120
  -- beats per minute, as in MIDI.
  -- @treturn number
  seconds = function(self)
    local finish = self:duration()
    local seconds, time, tempo = 0, 0, Tempo(120)
    for change, next_tempo in timeline_of(self.tempo):changes() do
      if change < finish then
        seconds = seconds + tempo:seconds(change - time)
        time, tempo = change, next_tempo
      end
    end
    return seconds + tempo:seconds(finish - time)
  end,

  --- Convert the Song to a MIDI file.
  -- @treturn MidiFile
  __tomidifile = function(self)
    return midi_conversion.song_to_midi_file(self)
  end,

  __tostringf = function(self, formatter)
    formatter:table_cons 'Song' {
      {'channels', self.channels},
    }
  end,

  __tostring = function(self)
    return tostringf(self, styles.abbrev)
  end,

  --- Convert the Song to LilyPond notation for sheet music engraving.
  -- Returns a table containing LilyPond engravings for the conductor's score
  -- and each individual part.
  -- @treturn table Map of part names to LilyPond content strings
  -- @usage
  -- local engravings = song:tolilypond()
  -- -- engravings["Conductor"] contains the full score with all parts
  -- -- engravings["Flute I"] contains just the first flute part
  tolilypond = function(self)
    return lilypond.tolilypond(self)
  end,
}

return _M
