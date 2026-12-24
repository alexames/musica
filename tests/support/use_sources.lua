-- Makes `require 'musica...'` load this checkout's sources, and
-- `require 'musica.tests...'` its tests, instead of an installed package.
-- Run it before a test, for example through LUA_INIT:
--
--   LUA_INIT=@support/use_sources.lua lua test_core_music.lua

local path = debug.getinfo(1, 'S').source:match('^@(.*)$')
local root = (path:match('^(.*[/\\])') or './') .. '../../'

-- Lua 5.1 loads a file into an environment with setfenv, later versions
-- with an argument to loadfile. llx.compat may not be reachable yet.
local function load_table(file)
  local env = {}
  local chunk = assert(loadfile(file, 't', env))
  local setfenv = rawget(_G, 'setfenv')
  if setfenv then setfenv(chunk, env) end
  chunk()
  return env
end

local modules = load_table(root .. 'musica-scm-1.rockspec').build.modules

local function file_for(name)
  if modules[name] then return modules[name] end
  if name == 'musica.tests' then return 'tests/init.lua' end
  local test = name:match('^musica%.tests%.([%w_%.]+)$')
  return test and 'tests/' .. test:gsub('%.', '/') .. '.lua'
end

-- Lua 5.1 calls the list `loaders`.
local searchers = package['searchers'] or package['loaders']
table.insert(searchers, 2, function(name)
  local file = file_for(name)
  if not file then return nil end
  -- Raise rather than return the message, which would make require move on
  -- to an installed copy.
  return assert(loadfile(root .. file))
end)
