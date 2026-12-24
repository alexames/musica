-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- The whole library, except for musica.generation.
-- What the submodules export is there directly, such as `musica.Pitch`, and by
-- submodule in `musica.modules`, such as `musica.modules.figure.merge`. Prefer
-- the second for a function whose name alone does not say what it works on.
--
-- `musica.generation` is not loaded here. It needs the native z3 binding
-- (lua-z3), which is optional and tied to the binary interface of the host
-- Lua, and `require 'musica'` works with or without it. Use
-- `require 'musica.generation'` for the constraint generator.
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
