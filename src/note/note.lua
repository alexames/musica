-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

local beat = require 'musica.beat'
local llx = require 'llx'
local pitch = require 'musica.pitch'
local tostringf_module = require 'llx.tostringf'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local exact_beats = beat.exact_beats
local isinstance = llx.isinstance
local tointeger = llx.tointeger
local Pitch = pitch.Pitch
local tostringf = tostringf_module.tostringf
local styles = tostringf_module.styles

local dynamics_module = require 'musica.dynamics'
local Dynamic = dynamics_module.Dynamic

local NoteArgs = llx.Schema{
  __name='NoteArgs',
  type=llx.Table,
  properties={
    time={type=llx.Number},
    duration={type=llx.Number},
  },
  required={'pitch', 'duration'},
}

--- Coerce a pitch value to a Pitch or a number.
-- A Pitch is kept, since its spelling (C sharp or D flat) matters in notation.
-- A number stays a number, and an enum becomes one.
local function coerce_pitch(value)
  if isinstance(value, llx.Number) or isinstance(value, Pitch) then
    return value
  end
  return tointeger(value)
end

--- Coerce a volume value to a number.
-- Accepts Dynamic objects or plain numbers.
local function coerce_volume(value)
  if value == nil then return 1.0 end
  if isinstance(value, Dynamic) then return value.volume end
  return value
end

local FIELDS =
  {'pitch', 'time', 'duration', 'volume', 'dynamic', 'articulation'}

--- A note, with a pitch, time, duration and volume.
-- The pitch is a Pitch, or a MIDI note number when the spelling is unknown;
-- `llx.tointeger(note.pitch)` is the MIDI note number of either. Notes compare
-- by how they sound, so C sharp equals D flat and equals 61.
--
-- Two optional fields are for sheet music as well. `dynamic` is the Dynamic
-- that was given as the volume, and is written where it changes.
-- `articulation` is an Articulation: it is written as a mark on a note of the
-- full duration, and MIDI export plays the note as it says.
Note = class 'Note' {
  --- Initializes a Note.
  __init = function(self, arg)
    llx.check_arguments{self=Note, arg=NoteArgs}
    self.pitch = coerce_pitch(arg.pitch)
    self.time = exact_beats(arg.time or 0)
    self.duration = exact_beats(arg.duration)
    self.volume = coerce_volume(arg.volume)
    self.dynamic = isinstance(arg.volume, Dynamic) and arg.volume
      or arg.dynamic
    self.articulation = arg.articulation
  end,

  --- Returns a new Note with some fields changed and the others kept.
  -- @tparam Note self
  -- @tparam table changes The new value of each field to change
  -- @treturn Note
  -- @usage
  -- local short = note:with{articulation=Articulation.staccato}
  with = function(self, changes)
    local args = {}
    for _, field in ipairs(FIELDS) do args[field] = self[field] end
    -- A dynamic says how loud the note was, not how loud it is now.
    if changes.volume ~= nil then args.dynamic = nil end
    for field, value in pairs(changes) do args[field] = value end
    return Note(args)
  end,

  --- Returns a new Note whose duration ends at the given finish time.
  -- @tparam Note self
  -- @tparam number finish The desired finish time
  -- @treturn Note A new Note with adjusted duration
  with_finish = function(self, finish)
    return self:with{duration=finish - self.time}
  end,

  --- Returns a new Note moved by an interval.
  -- @tparam Note self
  -- @tparam PitchInterval|number interval An interval or a number of semitones
  -- @treturn Note
  transpose = function(self, interval)
    local pitch
    if isinstance(self.pitch, Pitch) then
      pitch = self.pitch:transpose(interval)
    else
      pitch = self.pitch + tointeger(interval)
    end
    return self:with{pitch=pitch}
  end,

  --- Returns the time at which the note terminates.
  finish = function(self)
    return exact_beats(self.time + self.duration)
  end,

  --- Check equality of two notes.
  __eq = function(self, other)
    llx.check_arguments{self=Note, other=Note}
    return tointeger(self.pitch) == tointeger(other.pitch)
           and self.time == other.time
           and self.duration == other.duration
           and self.volume == other.volume
           and self.articulation == other.articulation
  end,

  --- Less-than comparison.
  -- Ordered by time, pitch, duration, then volume.
  __lt = function(self, other)
    if self.time ~= other.time then
      return self.time < other.time
    end
    local self_pitch = tointeger(self.pitch)
    local other_pitch = tointeger(other.pitch)
    if self_pitch ~= other_pitch then
      return self_pitch < other_pitch
    end
    if self.duration ~= other.duration then
      return self.duration < other.duration
    end
    return self.volume < other.volume
  end,

  --- Less-than-or-equal comparison.
  __le = function(self, other)
    return self == other or self < other
  end,

  __tostringf = function(self, formatter)
    local fields = {
      {'pitch', self.pitch},
      {'time', self.time},
      {'duration', self.duration},
      {'volume', self.volume},
    }
    if self.articulation then
      table.insert(fields, {'articulation', self.articulation})
    end
    formatter:table_cons 'Note'(fields)
  end,

  --- Returns a string representation of the note.
  __tostring = function(self)
    return tostringf(self, styles.abbrev)
  end,
}

return _M
