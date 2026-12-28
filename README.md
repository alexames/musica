# musica

Music theory utilities and algorithmic composition for Lua.

Provides data structures and operations for pitches, scales, chords, rhythm,
meter, and more. Includes a procedural music generation engine powered by
constraint solving with [Z3](https://github.com/Z3Prover/z3).

## Installation

```sh
luarocks install --server=https://alexames.github.io/luarocks-repository musica
```

This also installs [lua-z3](https://github.com/alexames/lua-z3). On 64-bit
Windows that includes Z3. Elsewhere it is built, which needs CMake, a C++20
compiler, and Z3 with its headers, such as Debian's `libz3-dev`.

## Usage

Pitches, chords and scales can be written by name or built from parts:

```lua
local musica = require 'musica'

local pitch = musica.Pitch('C4')               -- the same as musica.Pitch.c4
local scale = musica.Scale{tonic=pitch, mode=musica.Mode.major}
local chord = musica.Chord('Cmaj7')            -- or Chord{root=pitch, ...}

assert(scale[4] == musica.Pitch.g4)            -- degrees count from 0
assert(chord:inversion(1).bass == musica.Pitch.e4)
assert(musica.chord_of_numeral(scale, 'V7'):symbol() == 'G7')
assert(musica.identify_chord{64, 67, 72}:symbol() == 'C/E')
```

Notes make up figures, and figures played by channels make up a song, which
exports to MIDI and to [LilyPond](https://lilypond.org/) sheet music. Times are
in beats, which are quarter notes:

```lua
local musica = require 'musica'
local midi = require 'lua-midi'

local melody = musica.Figure{duration=4, melody={
  {pitch=musica.Pitch.c4, duration=1},
  {pitch=musica.Pitch.e4, duration=1},
  {pitch=musica.Pitch.g4, duration=2, volume=0.8},
}}

local song = musica.Song{
  tempo=musica.Tempo(96),
  meter=musica.TimeSignature{numerator=4, denominator=4},
  key=musica.Scale{tonic=musica.Pitch.c4, mode=musica.Mode.major},
}
local piano = song:make_channel(midi.instrument.acoustic_grand)
piano.figure_instances:insert(musica.FigureInstance(0, melody * 2))
piano.figure_instances:insert(musica.FigureInstance(8, melody:transpose(5)))

local midi_file = song:__tomidifile()          -- midi_file:write('song.mid')
local sheet_music = song:tolilypond().Conductor
```

Chord progressions are written as numerals or chord symbols. Voice leading
moves each voice as little as it can, and avoids parallel fifths and octaves.
Sheet music shows the chord symbols, articulations and dynamics, and the pitches
that a transposing instrument reads:

```lua
local musica = require 'musica'
local midi = require 'lua-midi'

local Pitch, Articulation = musica.Pitch, musica.Articulation
local key = musica.Scale{tonic=Pitch.c4, mode=musica.Mode.major}
local chords = musica.Progression{scale=key, numerals='I vi ii7 V7'}

local song = musica.Song{title='Study', key=key, harmony=chords}
local piano = song:make_channel(midi.instrument.acoustic_grand, {clef='grand'})
piano.figure_instances:insert(
  musica.FigureInstance(0, chords:lead_voices():to_figure()))
piano.figure_instances:insert(musica.FigureInstance(0, chords:bass_line()))

-- A clarinet in B flat sounds two semitones below what it reads.
local clarinet = song:make_channel(midi.instrument.clarinet, {transposition=-2})
local melody = musica.Figure{melody={
  {pitch=Pitch.e5, duration=1, articulation=Articulation.staccato,
   volume=musica.dynamics.mf},
  {duration=1},                                -- a rest
  {pitch=Pitch.g5, duration=2},
}}
clarinet.figure_instances:insert(musica.FigureInstance(0, melody))
local parts = song:tolilypond()                -- Conductor, and each part
```

Figures have transformations that return variations and leave the original as
it is. Those that make random choices take a seed, which gives the same result on
every version of Lua:

```lua
local musica = require 'musica'

local Pitch = musica.Pitch
local key = musica.Scale{tonic=Pitch.c4, mode=musica.Mode.major}
local theme = musica.Figure{melody={
  {pitch=Pitch.c4, duration=1}, {pitch=Pitch.e4, duration=1},
  {pitch=Pitch.g4, duration=2},
}}

local sequence = theme:sequence_in_scale(key, -1, 4)   -- 4 times, each lower
local answer = theme:invert_in_scale(key):retrograde()
local minor = theme:change_scale(key, key:parallel(musica.Mode.minor))
local filled = theme:add_passing_tones(key)
local varied = theme:vary(key, {seed=7, amount=0.5})
local whole = theme .. varied .. answer
```

`musica.modules.transform` lists them all.

A generator writes melodies that keep to rules, which Z3 solves:

```lua
local musica = require 'musica'
local generation = require 'musica.generation'

local scale = musica.Scale{tonic=musica.Pitch.d4, mode=musica.Mode.dorian}
local generator = generation.Generator{
  seed=1,
  context={num_notes=8},
  rules={
    generation.InScaleRule{scale=scale},
    generation.StartOnPitchRule{pitch=musica.Pitch.d4},
    generation.EndOnPitchRule{pitch=musica.Pitch.d4},
    generation.MaxIntervalRule{max_semitones=5},
    generation.TotalDurationRule{exact_total=8},
  },
}
local figure = generator:generate_one()        -- nil if the rules conflict
```

`ChordToneRule` fits a melody to a progression, `CounterpointRule` writes one
against another melody, and `LeapRecoveryRule`, `MaxRepeatsRule`,
`SingleClimaxRule` and `ForbiddenIntervalsRule` make it easier to sing.

What each submodule exports is also in `musica.modules`, where
`musica.modules.figure.merge` says more than `musica.merge`.

## Dependencies

- [Lua](https://www.lua.org/) 5.1 through 5.5, or [LuaJIT](https://luajit.org/) 2.x
- [llx](https://github.com/alexames/llx) >= 4.0 -- Lua extensions library
- [lua-midi](https://github.com/alexames/lua-midi) >= 2.0 -- MIDI file I/O
- [lua-z3](https://github.com/alexames/lua-z3) >= 0.1.3 -- Z3 constraint solver bindings, which only `musica.generation` loads

`musica-scm-1.rockspec` declares Lua 5.1 through 5.5;
`musica-luajit-scm-1.rockspec` ships the same modules against LuaJIT,
`llx-luajit` and `lua-midi-luajit`.

## Supported Lua Versions

musica runs unchanged on Lua 5.1, 5.2, 5.3, 5.4, 5.5 and LuaJIT. Its
sources are written in the Lua 5.1 syntax subset and reach what differs
between versions through `llx.compat`. `tests/test_portability.lua` fails on
any source that uses syntax or a library name one of those interpreters
lacks; tests that need Lua 5.3 syntax live in `tests/lua53/`.

Two things differ for code that uses musica on Lua 5.1 or LuaJIT:

- Those interpreters ignore `__len` on tables, so `#chord`, `#scale`,
  `#mode`, `#quality`, `#rhythm`, `#meter` and the rest read 0 there. Use
  `compat.len(value)` from `llx.compat`, which honours `__len` everywhere.
- `mode << n` and `mode >> n` need the Lua 5.3 operators. Use
  `mode:rotate_left(n)` and `mode:rotate_right(n)`, which work everywhere.

## Documentation

API documentation is generated with [LDoc](https://github.com/lunarmodules/LDoc)
and published to [GitHub Pages](https://alexames.github.io/musica).

To generate locally:

```sh
luarocks install ldoc
ldoc .
```

## Running Tests

`tests/support/use_sources.lua` makes the tests load this checkout's sources
rather than an installed musica. llx, lua-midi and lua-z3 must be installed. In a
POSIX shell, this runs them all:

```sh
cd tests
export LUA_INIT=@support/use_sources.lua
for f in test_*.lua; do lua5.4 "$f" || echo "$f failed"; done
```

On Windows, `run_tests.ps1` does the same, with the rocks that
`luarocks make` installed for the project. `.github/test_versions.sh` installs
everything on a stock Lua of any version, and runs the tests.

## License

[MIT](LICENSE)
