-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- The whole library, except for musica.generation.
-- What the submodules export is there directly, such as `musica.Pitch`, and by
-- submodule in `musica.modules`, such as `musica.modules.figure.merge`. Prefer
-- the second for a function whose name alone does not say what it works on.
--
-- `musica.generation`, the constraint generator, is not loaded here, but by
-- `require 'musica.generation'`. It loads lua-z3, a native module, which a
-- program that embeds Lua may not have or allow.
-- @module musica

local llx = require 'llx'

local SUBMODULES = {
  'accidental',
  'articulation',
  'beat',
  'channel',
  'chord',
  'contour',
  'direction',
  'drums',
  'dynamics',
  'figure',
  'harmony',
  'interval_quality',
  'key_signature',
  'lilypond',
  'melodic',
  'meter',
  'midi_conversion',
  'mode',
  'modes',
  'note',
  'pitch',
  'pitch_class',
  'pitch_interval',
  'progression',
  'quality',
  'rhythm',
  'ring',
  'scale',
  'scale_degree',
  'scale_index',
  'song',
  'spiral',
  'stamper',
  'tempo',
  'time_signature',
  'timeline',
  'transform',
  'util',
}

-- The global table stays locked while the submodules load, so an accidental
-- global assignment in one of them raises; `with` unlocks it even when a
-- load raises.
return llx.contextlib.with(llx.lock_global_table(), function()
  local exports, modules = {}, {}
  for i, name in ipairs(SUBMODULES) do
    -- In parentheses, for the first result of require alone.
    local module = (require('musica.' .. name))
    exports[i] = module
    modules[name] = module
  end
  exports.modules = modules
  return require 'llx.flatten_submodules'(exports)
end)
