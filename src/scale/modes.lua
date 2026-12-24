-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

local llx = require 'llx'
local mode = require 'musica.mode'
local pitch_interval = require 'musica.pitch_interval'

local _ENV, _M = llx.environment.create_module_environment()

local Mode = mode.Mode
local PitchInterval = pitch_interval.PitchInterval

local diatonic_intervals = llx.List{
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.half,
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.half,
}

local diatonic_modes_names = llx.List{
  'ionian',
  'dorian',
  'phrygian',
  'lydian',
  'mixolydian',
  'aeolian',
  'locrian',
}

assert(#diatonic_modes_names == #diatonic_intervals)
for i, name in ipairs(diatonic_modes_names) do
  Mode[name] = Mode(llx.List.__shl(diatonic_intervals, i - 1))
end

Mode.major = Mode.ionian
Mode.minor = Mode.aeolian

-- Minor with the raised degrees that lead to its tonic. Melodic minor is the
-- ascending form; descending, it is Mode.minor.
Mode.harmonic_minor = Mode(llx.List{2, 1, 2, 2, 1, 3, 1})
Mode.melodic_minor = Mode(llx.List{2, 1, 2, 2, 2, 2, 1})

Mode.major_pentatonic = Mode(llx.List{2, 2, 3, 2, 3})
Mode.minor_pentatonic = Mode(llx.List{3, 2, 2, 3, 2})

-- The pentatonic scales with a blue note.
Mode.blues = Mode(llx.List{3, 2, 1, 1, 3, 2})
Mode.major_blues = Mode(llx.List{2, 1, 1, 3, 2, 3})

Mode.whole_tone = Mode(llx.List{
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.whole,
  PitchInterval.whole,
})

Mode.chromatic = Mode(llx.List{
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
  PitchInterval.half,
})

return _M
