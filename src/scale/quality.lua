-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Chord qualities: the intervals of a chord above its root.
-- @module musica.quality

local llx = require 'llx'
local compat = require 'llx.compat'
local pitch = require 'musica.pitch'
local pitch_interval = require 'musica.pitch_interval'
local util = require 'musica.util'

local _ENV, _M = llx.environment.create_module_environment()

local multi_index = util.multi_index
local tointeger = llx.tointeger
local Pitch = pitch.Pitch
local PitchInterval = pitch_interval.PitchInterval

local QualityByPitches = llx.Schema{
  __name='QualityByPitches',
  type=llx.Table,
  properties={
    pitches={
      type=llx.List,
      items={type=Pitch},
    },
    name={type=llx.String},
  },
  required={'pitches'},
}

local QualityByPitchIntervals = llx.Schema{
  __name='QualityByPitchIntervals',
  type=llx.Table,
  properties={
    pitch_intervals={
      type=llx.List,
      items={type=PitchInterval},
    },
    name={type=llx.String},
  },
  required={'pitch_intervals'},
}

-- The symbol of each of `qualities`.
local symbols = llx.List{}

Quality = llx.class 'Quality' {
  __init = function(self, args)
    self.name = args.name
    local pitch_intervals = args.pitch_intervals
    local pitches = args.pitches
    if pitch_intervals then
      -- Defensive copy to avoid mutating the caller's list
      pitch_intervals = llx.List(pitch_intervals)
      if pitch_intervals[1] ~= PitchInterval.unison then
        local first_interval = pitch_intervals[1]
        for i, interval in ipairs(pitch_intervals) do
          pitch_intervals[i] = interval - first_interval
        end
      end
    elseif pitches then
      pitch_intervals = llx.List{}
      -- Defensive copy to avoid mutating the caller's list
      pitches = llx.List(pitches)
      table.sort(pitches)
      local first_pitch = pitches[1]
      for i, pitch in ipairs(pitches) do
        pitch_intervals[i] = pitch - first_pitch
      end
    end
    self.pitch_intervals = pitch_intervals
  end,

  --- Whether another quality has the same intervals in semitones, however
  -- either is spelled.
  -- @tparam Quality self
  -- @tparam Quality other
  -- @treturn boolean
  sounds_like = function(self, other)
    local intervals, others = self.pitch_intervals, other.pitch_intervals
    if #intervals ~= #others then return false end
    for i, interval in ipairs(intervals) do
      if tointeger(interval) ~= tointeger(others[i]) then return false end
    end
    return true
  end,

  --- What a chord symbol has after its root, such as "m7" and "" for major.
  -- @treturn string|nil nil when the quality has no name
  symbol = function(self)
    for i, quality in ipairs(qualities) do
      if quality == self then return symbols[i] end
    end
    return nil
  end,

  __index = multi_index(function(self, index)
    return self.pitch_intervals[index]
  end),

  __eq = function(self, other)
    return self.pitch_intervals == other.pitch_intervals
  end,

  __lt = function(self, other)
    local a, b = self.pitch_intervals, other.pitch_intervals
    local n = math.min(#a, #b)
    for i = 1, n do
      if a[i] ~= b[i] then return a[i] < b[i] end
    end
    return #a < #b
  end,

  __le = function(self, other)
    return self == other or self < other
  end,

  __len = function(self)
    return #self.pitch_intervals
  end;

  __tostring = function(self)
    if self.name then
      return compat.format("Quality.%s", self.name)
    end
    return compat.format("Quality{pitch_intervals=%s}", self.pitch_intervals)
  end;
}

-- The qualities that have a name: the name, the symbol, the notes as {interval
-- number from 0, semitones}, and other symbols that are read as the same. The
-- plainest come first.
local QUALITIES = {
  {'major', '',
   {{0, 0}, {2, 4}, {4, 7}},
   {'maj', 'M'}},
  {'minor', 'm',
   {{0, 0}, {2, 3}, {4, 7}},
   {'min', '-'}},
  {'augmented', 'aug',
   {{0, 0}, {2, 4}, {4, 8}},
   {'+'}},
  {'diminished', 'dim',
   {{0, 0}, {2, 3}, {4, 6}},
   {'o', '\194\176'}},
  {'dominant_seventh', '7',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}},
   {'dom7'}},
  {'major_seventh', 'maj7',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}},
   {'M7', '\206\148', '\206\1487'}},
  {'minor_seventh', 'm7',
   {{0, 0}, {2, 3}, {4, 7}, {6, 10}},
   {'min7', '-7'}},
  {'half_diminished_seventh', 'm7b5',
   {{0, 0}, {2, 3}, {4, 6}, {6, 10}},
   {'\195\184', '\195\1847', 'min7b5', '-7b5'}},
  {'diminished_seventh', 'dim7',
   {{0, 0}, {2, 3}, {4, 6}, {6, 9}},
   {'o7', '\194\1767'}},
  {'minor_major_seventh', 'mmaj7',
   {{0, 0}, {2, 3}, {4, 7}, {6, 11}},
   {'mM7', 'mMaj7', 'm(maj7)', 'minmaj7', '-maj7'}},
  {'augmented_seventh', 'aug7',
   {{0, 0}, {2, 4}, {4, 8}, {6, 10}},
   {'+7', '7#5'}},
  {'augmented_major_seventh', 'augmaj7',
   {{0, 0}, {2, 4}, {4, 8}, {6, 11}},
   {'+maj7', 'maj7#5', 'M7#5'}},
  {'dominant_seventh_flat_fifth', '7b5',
   {{0, 0}, {2, 4}, {4, 6}, {6, 10}},
   {}},
  {'dominant_ninth', '9',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 14}},
   {}},
  {'major_ninth', 'maj9',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}, {8, 14}},
   {'M9'}},
  {'minor_ninth', 'm9',
   {{0, 0}, {2, 3}, {4, 7}, {6, 10}, {8, 14}},
   {'min9', '-9'}},
  {'dominant_seventh_flat_ninth', '7b9',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 13}},
   {}},
  {'dominant_seventh_sharp_ninth', '7#9',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 15}},
   {}},
  {'dominant_eleventh', '11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 14}, {10, 17}},
   {}},
  {'major_eleventh', 'maj11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}, {8, 14}, {10, 17}},
   {'M11'}},
  {'minor_eleventh', 'm11',
   {{0, 0}, {2, 3}, {4, 7}, {6, 10}, {8, 14}, {10, 17}},
   {'min11', '-11'}},
  {'dominant_seventh_sharp_eleventh', '7#11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {10, 18}},
   {}},
  {'major_seventh_sharp_eleventh', 'maj7#11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}, {10, 18}},
   {'M7#11'}},
  {'dominant_thirteenth', '13',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 14}, {10, 17}, {12, 21}},
   {}},
  {'major_thirteenth', 'maj13',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}, {8, 14}, {10, 17}, {12, 21}},
   {'M13'}},
  {'minor_thirteenth', 'm13',
   {{0, 0}, {2, 3}, {4, 7}, {6, 10}, {8, 14}, {10, 17}, {12, 21}},
   {'min13', '-13'}},
  {'major_sixth', '6',
   {{0, 0}, {2, 4}, {4, 7}, {5, 9}},
   {'maj6', 'M6', 'add6'}},
  {'minor_sixth', 'm6',
   {{0, 0}, {2, 3}, {4, 7}, {5, 9}},
   {'min6', '-6', 'madd6'}},
  {'six_nine', '6/9',
   {{0, 0}, {2, 4}, {4, 7}, {5, 9}, {8, 14}},
   {'69'}},
  {'minor_six_nine', 'm6/9',
   {{0, 0}, {2, 3}, {4, 7}, {5, 9}, {8, 14}},
   {'m69'}},
  {'added_ninth', 'add9',
   {{0, 0}, {2, 4}, {4, 7}, {8, 14}},
   {'add2'}},
  {'minor_added_ninth', 'madd9',
   {{0, 0}, {2, 3}, {4, 7}, {8, 14}},
   {'madd2'}},
  {'suspended_fourth', 'sus4',
   {{0, 0}, {3, 5}, {4, 7}},
   {'sus'}},
  {'suspended_second', 'sus2',
   {{0, 0}, {1, 2}, {4, 7}},
   {}},
  {'dominant_seventh_suspended_fourth', '7sus4',
   {{0, 0}, {3, 5}, {4, 7}, {6, 10}},
   {'7sus'}},
  {'dominant_ninth_suspended_fourth', '9sus4',
   {{0, 0}, {3, 5}, {4, 7}, {6, 10}, {8, 14}},
   {'9sus'}},
  {'power', '5',
   {{0, 0}, {4, 7}},
   {}},
  {'dominant_seventh_flat_thirteenth', '7b13',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {12, 20}},
   {}},
  {'augmented_seventh_flat_ninth', '7#5b9',
   {{0, 0}, {2, 4}, {4, 8}, {6, 10}, {8, 13}},
   {'aug7b9', '+7b9', '7b9#5'}},
  {'augmented_seventh_sharp_ninth', '7#5#9',
   {{0, 0}, {2, 4}, {4, 8}, {6, 10}, {8, 15}},
   {'aug7#9', '+7#9', '7#9#5', '7alt', 'alt'}},
  {'dominant_seventh_flat_fifth_flat_ninth', '7b5b9',
   {{0, 0}, {2, 4}, {4, 6}, {6, 10}, {8, 13}},
   {'7b9b5'}},
  {'augmented_ninth', '9#5',
   {{0, 0}, {2, 4}, {4, 8}, {6, 10}, {8, 14}},
   {'aug9', '+9'}},
  {'dominant_ninth_flat_fifth', '9b5',
   {{0, 0}, {2, 4}, {4, 6}, {6, 10}, {8, 14}},
   {}},
  {'dominant_ninth_sharp_eleventh', '9#11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 14}, {10, 18}},
   {}},
  {'major_ninth_sharp_eleventh', 'maj9#11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 11}, {8, 14}, {10, 18}},
   {'M9#11'}},
  {'dominant_thirteenth_sharp_eleventh', '13#11',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 14}, {10, 18}, {12, 21}},
   {}},
  {'dominant_thirteenth_flat_ninth', '13b9',
   {{0, 0}, {2, 4}, {4, 7}, {6, 10}, {8, 13}, {12, 21}},
   {}},
  {'dominant_thirteenth_suspended_fourth', '13sus4',
   {{0, 0}, {3, 5}, {4, 7}, {6, 10}, {8, 14}, {12, 21}},
   {'13sus'}},
  {'minor_major_ninth', 'mmaj9',
   {{0, 0}, {2, 3}, {4, 7}, {6, 11}, {8, 14}},
   {'mM9', 'mMaj9', 'm(maj9)', 'minmaj9', '-maj9'}},
  {'half_diminished_ninth', 'm9b5',
   {{0, 0}, {2, 3}, {4, 6}, {6, 10}, {8, 14}},
   {'\195\1849', 'min9b5', '-9b5'}},
  {'diminished_major_seventh', 'dimmaj7',
   {{0, 0}, {2, 3}, {4, 6}, {6, 11}},
   {'dimM7', 'omaj7', '\194\176maj7'}},
  {'added_eleventh', 'add11',
   {{0, 0}, {2, 4}, {4, 7}, {10, 17}},
   {'add4'}},
  {'minor_added_eleventh', 'madd11',
   {{0, 0}, {2, 3}, {4, 7}, {10, 17}},
   {'madd4'}},
  {'major_flat_fifth', 'majb5',
   {{0, 0}, {2, 4}, {4, 6}},
   {'(b5)'}},
}

-- The last of QUALITIES that is common. The notes of the rarer ones after it
-- are often better called something plainer, without a fifth or on a bass.
local LAST_COMMON = 'power'

--- Every quality that has a name, the plainest first.
qualities = llx.List{}

--- How many of `qualities`, from the first, are common.
common_quality_count = 0

local quality_by_symbol = {}

for _, row in ipairs(QUALITIES) do
  local name, symbol, notes, aliases = row[1], row[2], row[3], row[4]
  local intervals = llx.List{}
  for i, note in ipairs(notes) do
    intervals[i] = PitchInterval{number=note[1], semitone_interval=note[2]}
  end
  local quality = Quality{name=name, pitch_intervals=intervals}
  Quality[name] = quality
  qualities:insert(quality)
  symbols:insert(symbol)
  if name == LAST_COMMON then common_quality_count = #qualities end
  quality_by_symbol[symbol] = quality
  for _, alias in ipairs(aliases) do quality_by_symbol[alias] = quality end
end

--- The quality that a chord symbol names after its root.
-- @tparam string symbol Such as "m7", or "" for major
-- @treturn Quality|nil nil when there is none
function quality_of_symbol(symbol)
  return quality_by_symbol[symbol]
end

return _M
