-- Runs every suite listed in tests/init.lua.
-- Usage: lua tests/test_suite.lua
--
-- The suites are found by path because nothing installs tests/. That also
-- makes this file test the checkout's sources rather than an installed copy.

local path = debug.getinfo(1, 'S').source:match('^@(.*)$')
dofile((path:match('^(.*[/\\])') or './') .. 'support/use_sources.lua')

local unit = require 'llx.unit'
require 'musica.tests'

os.exit(unit.run_unit_tests() == 0 and 0 or 1)
