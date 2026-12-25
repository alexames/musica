-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Generation module for procedural music creation using Z3 constraint solving.
-- @module musica.generation

local llx = require 'llx'

-- Before the lock, since older versions of the binding set globals.
local has_z3, z3_error = pcall(require, 'z3')

-- The global table stays locked while the submodules load, so an accidental
-- global assignment in one of them raises; `with` unlocks it even when a
-- load raises.
return llx.contextlib.with(llx.lock_global_table(), function()
  -- The rest of musica works without lua-z3; see src/init.lua. Say why it did
  -- not load here, rather than deep inside a submodule require.
  if not has_z3 then
    error("musica.generation requires lua-z3, which did not load: "
      .. tostring(z3_error), 2)
  end

  return require 'llx.flatten_submodules' {
    require 'musica.generation.context',
    require 'musica.generation.generator',
    require 'musica.generation.rule',
    require 'musica.generation.rules',
  }
end)
