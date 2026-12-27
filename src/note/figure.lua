-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Figures: notes with a length, which can be joined, repeated and merged.
-- @module musica.figure

local beat = require 'musica.beat'
local llx = require 'llx'
local note = require 'musica.note'
local tostringf_module = require 'llx.tostringf'
local tostringf = tostringf_module.tostringf
local styles = tostringf_module.styles

local _ENV, _M = llx.environment.create_module_environment()

local check_arguments = llx.check_arguments
local class = llx.class
local exact_beats = beat.exact_beats
local map = llx.functional.map
local Note = note.Note

local FigureArgs = llx.Schema{
  __name='FigureArgs',
  type=llx.Table,
  properties={
    duration={type=llx.Number},
    notes={type=llx.Table, items={type=llx.Table}},
    melody={type=llx.Table, items={type=llx.Table}},
  },
}

--- Whether a figure has the duration that its notes gave it.
local function is_measured(figure)
  return figure._measured ~= nil and figure._measured == figure.duration
end

--- Notes, and the time that they take.
-- @type Figure
Figure = class 'Figure' {
  --- Constructor.
  -- @function Figure:__init
  -- @tparam Figure self
  -- @tparam table args
  -- @tparam[opt] number args.duration Length in beats (default: until the last
  -- note, or the last rest of a melody, ends; notes added to the figure later
  -- do not change it)
  -- @tparam[opt] List args.notes Notes with their times
  -- @tparam[opt] List args.melody Notes that follow one another, whose times
  -- are worked out. One without a pitch is a rest.
  __init = function(self, args)
    check_arguments{self=Figure, args=FigureArgs}
    local finish = 0
    local notes = args.notes
    local melody = args.melody
    local new_notes = llx.List{}
    if notes then
      for i, note in ipairs(notes) do
        new_notes[i] = Note(note)
        finish = math.max(finish, new_notes[i]:finish())
      end
    elseif melody then
      for i, note in ipairs(melody) do
        if type(note.duration) ~= 'number' then
          error('Figure: note ' .. i .. ' of the melody needs a duration', 2)
        end
        if note.pitch ~= nil then
          new_notes:insert(Note{pitch=note.pitch, time=finish,
                                duration=note.duration, volume=note.volume,
                                dynamic=note.dynamic,
                                articulation=note.articulation})
        end
        finish = exact_beats(finish + note.duration)
      end
    end
    self.duration = exact_beats(args.duration or finish)
    -- One that nobody asked for need not agree with that of other figures.
    self._measured = args.duration == nil and self.duration or nil
    self.notes = new_notes
  end,

  apply = function(self, transformation)
    return self:_remade(self.duration, map(transformation, self.notes))
  end,

  --- A figure made from this one. It merges as this one does: when nobody gave
  -- this one a duration, nobody gave the new one its own.
  _remade = function(self, duration, notes)
    local result = Figure{duration=duration, notes=notes}
    result._measured = is_measured(self) and result.duration or nil
    return result
  end,

  --- Returns a new Figure with every note moved by an interval.
  -- @tparam Figure self
  -- @tparam PitchInterval|number interval An interval or a number of semitones
  -- @treturn Figure
  transpose = function(self, interval)
    return self:apply(function(note) return note:transpose(interval) end)
  end,

  __add = function(self, other)
    return merge({self, other})
  end,

  __mul = function(self, repetitions)
    return repeat_figure(self, repetitions)
  end,

  __concat = function(self, other)
    return concatenate({self, other})
  end,

  __eq = function(self, other)
    return self.duration == other.duration and self.notes == other.notes
  end,

  __tostringf = function(self, formatter)
    formatter:table_cons 'Figure' {
      {'duration', self.duration},
      {'notes', self.notes, element_style=styles.abbrev},
    }
  end,

  __tostring = function(self)
    return tostringf(self, styles.abbrev)
  end,
}

--- Plays figures together.
-- Those that were given a duration must have the same one, which the result
-- has too. When none was given one, the result lasts as long as the longest.
-- @tparam List figures
-- @treturn Figure
function merge(figures)
  local duration, longest = nil, nil
  local result = llx.List{}
  for _, figure in ipairs(figures) do
    if is_measured(figure) then
      longest = math.max(longest or 0, figure.duration)
    elseif duration == nil then
      duration = figure.duration
    elseif duration ~= figure.duration then
      error('Cannot merge figures with different durations: '
            .. duration .. ' ~= ' .. figure.duration, 2)
    end

    for i, note in ipairs(figure.notes) do
      result:insert(Note(note))
    end
  end
  local merged = Figure{duration=duration or longest, notes=result}
  merged._measured = duration == nil and merged.duration or nil
  return merged
end

function concatenate(figures)
  local offset = 0
  local all_measured = true
  local result = llx.List{}
  for i, figure in ipairs(figures) do
    for j, note in ipairs(figure.notes) do
      result:insert(Note(note):with{time=note.time + offset})
    end
    offset = exact_beats(offset + figure.duration)
    all_measured = all_measured and is_measured(figure)
  end
  local joined = Figure{duration=offset, notes=result}
  joined._measured = all_measured and joined.duration or nil
  return joined
end

function repeat_figure(figure, repeat_count)
  repeat_count = repeat_count or 2
  return concatenate(llx.List{figure} * repeat_count)
end

function repeat_volta(figure, endings)
  local figures = llx.List{}
  for i, ending in ipairs(endings) do
    figures:extend({figure, ending})
  end
  return concatenate(figures)
end

return _M
