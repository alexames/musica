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

-- Those of the ascending melodic minor, by the degree they start on.
Mode.dorian_flat_second = Mode.melodic_minor:rotate_left(1)
Mode.lydian_augmented = Mode.melodic_minor:rotate_left(2)
Mode.lydian_dominant = Mode.melodic_minor:rotate_left(3)
Mode.mixolydian_flat_sixth = Mode.melodic_minor:rotate_left(4)
Mode.locrian_natural_second = Mode.melodic_minor:rotate_left(5)
Mode.altered = Mode.melodic_minor:rotate_left(6)

-- Those of harmonic minor.
Mode.locrian_natural_sixth = Mode.harmonic_minor:rotate_left(1)
Mode.ionian_augmented = Mode.harmonic_minor:rotate_left(2)
Mode.ukrainian_dorian = Mode.harmonic_minor:rotate_left(3)
Mode.phrygian_dominant = Mode.harmonic_minor:rotate_left(4)
Mode.lydian_sharp_second = Mode.harmonic_minor:rotate_left(5)
Mode.ultralocrian = Mode.harmonic_minor:rotate_left(6)

Mode.harmonic_major = Mode(llx.List{2, 2, 1, 2, 1, 3, 1})
Mode.double_harmonic = Mode(llx.List{1, 3, 1, 2, 1, 3, 1})
Mode.hungarian_minor = Mode(llx.List{2, 1, 3, 1, 1, 3, 1})
Mode.neapolitan_minor = Mode(llx.List{1, 2, 2, 2, 1, 3, 1})
Mode.neapolitan_major = Mode(llx.List{1, 2, 2, 2, 2, 2, 1})

-- Those that divide the octave evenly.
Mode.diminished = Mode(llx.List{2, 1, 2, 1, 2, 1, 2, 1})
Mode.dominant_diminished = Mode(llx.List{1, 2, 1, 2, 1, 2, 1, 2})
Mode.augmented = Mode(llx.List{3, 1, 3, 1, 3, 1})

-- Seven notes and a passing note, which puts the notes of a chord on the beat.
Mode.bebop_major = Mode(llx.List{2, 2, 1, 2, 1, 1, 2, 1})
Mode.bebop_dominant = Mode(llx.List{2, 2, 1, 2, 2, 1, 1, 1})

-- Pentatonic scales of Japan.
Mode.hirajoshi = Mode(llx.List{2, 1, 4, 1, 4})
Mode.insen = Mode(llx.List{1, 4, 2, 3, 2})
Mode.iwato = Mode(llx.List{1, 4, 1, 4, 2})

-- In the order in which a name is chosen for a mode that has two.
local MODE_NAMES = {
  'major', 'minor', 'dorian', 'phrygian', 'lydian', 'mixolydian', 'locrian',
  'ionian', 'aeolian', 'harmonic_minor', 'melodic_minor', 'major_pentatonic',
  'minor_pentatonic', 'blues', 'major_blues', 'whole_tone', 'chromatic',
  'dorian_flat_second', 'lydian_augmented', 'lydian_dominant',
  'mixolydian_flat_sixth', 'locrian_natural_second', 'altered',
  'locrian_natural_sixth', 'ionian_augmented', 'ukrainian_dorian',
  'phrygian_dominant', 'lydian_sharp_second', 'ultralocrian',
  'harmonic_major', 'double_harmonic', 'hungarian_minor', 'neapolitan_minor',
  'neapolitan_major', 'diminished', 'dominant_diminished', 'augmented',
  'bebop_major', 'bebop_dominant', 'hirajoshi', 'insen', 'iwato',
}

--- The names of the modes that have one, as fields of Mode.
mode_names = llx.List(MODE_NAMES)

--- The name of a mode, such as "dorian".
-- @tparam Mode mode
-- @treturn string|nil nil when it has none
function name_of_mode(mode)
  for _, name in ipairs(MODE_NAMES) do
    if Mode[name] == mode then return name end
  end
  return nil
end

return _M
