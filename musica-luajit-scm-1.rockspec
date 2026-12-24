rockspec_format = "3.0"
package = "musica-luajit"
version = "scm-1"

source = {
   url = "git+https://github.com/alexames/musica.git",
   branch = "main",
}

description = {
   summary = "Music theory utilities and algorithmic composition for LuaJIT",
   detailed = [[
A library for music theory operations and algorithmic composition.
Includes pitch, scale, chord, rhythm, and meter representations,
as well as procedural music generation using constraint solving.

The same sources as the musica rock, declared against LuaJIT 2.x.
   ]],
   homepage = "https://github.com/alexames/musica",
   license = "MIT",
   maintainer = "Alexander Ames <Alexander.Ames@gmail.com>",
   labels = {
      "music",
      "music-theory",
      "composition",
      "algorithmic",
   },
}

dependencies = {
   "luajit >= 2.0",
   "llx-luajit >= 4.0",
   "lua-midi-luajit >= 1.3",
   -- NOTE: `lua-z3` is an OPTIONAL dependency, required only by the
   -- `musica.generation` submodule (Z3 constraint solving). It is not listed
   -- here because (a) the core library must install and load without it, and
   -- (b) the native binding is ABI-bound to the host Lua and is distributed via
   -- the alexames/vcpkg-registry rather than public LuaRocks. Install lua-z3
   -- separately to use musica.generation.
}

test = {
   type = "command",
   command = "cd tests && export LUA_INIT=@support/use_sources.lua && for f in test_*.lua; do echo \"=== $f ===\"; luajit \"$f\" || exit 1; done",
}

build = {
   type = "builtin",
   modules = {
      -- Main entry point
      ["musica"] = "src/init.lua",

      -- Utility
      ["musica.util"] = "src/util/util.lua",
      ["musica.ring"] = "src/util/ring.lua",
      ["musica.spiral"] = "src/util/spiral.lua",

      -- Pitch
      ["musica.accidental"] = "src/pitch/accidental.lua",
      ["musica.direction"] = "src/pitch/direction.lua",
      ["musica.interval_quality"] = "src/pitch/interval_quality.lua",
      ["musica.pitch"] = "src/pitch/pitch.lua",
      ["musica.pitch_class"] = "src/pitch/pitch_class.lua",
      ["musica.pitch_interval"] = "src/pitch/pitch_interval.lua",
      ["musica.pitch_util"] = "src/pitch/pitch_util.lua",

      -- Scale / Harmony
      ["musica.chord"] = "src/scale/chord.lua",
      ["musica.mode"] = "src/scale/mode.lua",
      ["musica.modes"] = "src/scale/modes.lua",
      ["musica.quality"] = "src/scale/quality.lua",
      ["musica.melodic"] = "src/scale/melodic.lua",
      ["musica.scale"] = "src/scale/scale.lua",
      ["musica.scale_degree"] = "src/scale/scale_degree.lua",
      ["musica.scale_index"] = "src/scale/scale_index.lua",

      -- Rhythm / Time
      ["musica.beat"] = "src/rhythm/beat.lua",
      ["musica.meter"] = "src/rhythm/meter.lua",
      ["musica.rhythm"] = "src/rhythm/rhythm.lua",
      ["musica.tempo"] = "src/rhythm/tempo.lua",
      ["musica.time_signature"] = "src/rhythm/time_signature.lua",

      -- Note / Figure
      ["musica.channel"] = "src/note/channel.lua",
      ["musica.drums"] = "src/note/drums.lua",
      ["musica.figure"] = "src/note/figure.lua",
      ["musica.note"] = "src/note/note.lua",
      ["musica.stamper"] = "src/note/stamper.lua",

      -- Expression
      ["musica.articulation"] = "src/expression/articulation.lua",
      ["musica.dynamics"] = "src/expression/dynamics.lua",

      -- Song / Export
      ["musica.harmony"] = "src/scale/harmony.lua",
      ["musica.instrument"] = "src/song/instrument.lua",
      ["musica.key_signature"] = "src/song/key_signature.lua",
      ["musica.lilypond"] = "src/song/lilypond.lua",
      ["musica.midi_conversion"] = "src/song/midi_conversion.lua",
      ["musica.timeline"] = "src/song/timeline.lua",
      ["musica.pattern"] = "src/song/pattern.lua",
      ["musica.song"] = "src/song/song.lua",

      -- Contour (shape description / classification / realization)
      ["musica.contour"] = "src/contour/init.lua",
      ["musica.contour.analysis"] = "src/contour/analysis.lua",
      ["musica.contour.frame"] = "src/contour/frame.lua",
      ["musica.contour.contour"] = "src/contour/contour.lua",
      ["musica.contour.sequence"] = "src/contour/sequence.lua",
      ["musica.contour.vocabulary"] = "src/contour/vocabulary.lua",

      -- Generation
      ["musica.generation"] = "src/generation/init.lua",
      ["musica.generation.context"] = "src/generation/context.lua",
      ["musica.generation.generator"] = "src/generation/generator.lua",
      ["musica.generation.rule"] = "src/generation/rule.lua",
      ["musica.generation.rules"] = "src/generation/rules/init.lua",
      ["musica.generation.rules.boundary"] = "src/generation/rules/boundary.lua",
      ["musica.generation.rules.composite"] = "src/generation/rules/composite.lua",
      ["musica.generation.rules.contour"] = "src/generation/rules/contour.lua",
      ["musica.generation.rules.duration"] = "src/generation/rules/duration.lua",
      ["musica.generation.rules.in_scale"] = "src/generation/rules/in_scale.lua",
      ["musica.generation.rules.interval"] = "src/generation/rules/interval.lua",
      ["musica.generation.rules.monotonic"] = "src/generation/rules/monotonic.lua",
      ["musica.generation.rules.overshoot"] = "src/generation/rules/overshoot.lua",
      ["musica.generation.rules.range"] = "src/generation/rules/range.lua",
      ["musica.generation.rules.volume"] = "src/generation/rules/volume.lua",
   },
}
