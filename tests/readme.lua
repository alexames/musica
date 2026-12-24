local unit = require 'llx.unit'
local llx = require 'llx'
local musica = require 'musica'

local compile = rawget(_G, 'loadstring') or rawget(_G, 'load')
local main_file = llx.main_file

-- The Lua blocks of the README beside the directory of this file.
local function examples()
  local path = debug.getinfo(1, 'S').source:match('^@(.*)$')
  local file = assert(io.open(
    (path:match('^(.*[/\\])') or './') .. '../README.md'))
  local text = file:read('*a'):gsub('\r\n', '\n')
  file:close()
  local result = {}
  for code in text:gmatch('```lua\n(.-)```') do table.insert(result, code) end
  return result
end

_ENV = unit.create_test_env(_ENV)

describe('README', function()
  it('should have examples that work', function()
    local ran, skipped = 0, 0
    for i, code in ipairs(examples()) do
      local chunk = assert(compile(code, '=README example ' .. i))
      -- Generation needs z3, which is optional.
      if code:find('musica.generation', 1, true)
          and not package.loaded['musica.generation'] then
        skipped = skipped + 1
      else
        chunk()
        ran = ran + 1
      end
    end
    expect(ran >= 2).to.be_truthy()
    expect(ran + skipped).to.be_equal_to(3)
  end)
end)

describe('The musica namespace', function()
  it('should have each submodule by name', function()
    for _, name in ipairs{'pitch', 'figure', 'contour', 'beat', 'dynamics',
        'lilypond', 'harmony'} do
      expect(musica.modules[name] == require('musica.' .. name)).to.be_truthy()
    end
    expect(musica.modules.figure.merge == musica.merge).to.be_truthy()
    expect(musica.modules.pitch.Pitch == musica.Pitch).to.be_truthy()
  end)

  it('should list every core module of the rockspec', function()
    local path = debug.getinfo(1, 'S').source:match('^@(.*)$')
    local file = assert(io.open((path:match('^(.*[/\\])') or './')
      .. '../musica-scm-1.rockspec'))
    local count = 0
    for name in file:read('*a'):gmatch('%["musica%.([%w_%.]+)"%]') do
      -- pitch_util is for the use of the pitch modules only.
      if not name:find('%.') and name ~= 'generation'
          and name ~= 'pitch_util' then
        expect(musica.modules[name] == require('musica.' .. name))
          .to.be_truthy()
        count = count + 1
      end
    end
    file:close()
    expect(count > 30).to.be_truthy()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
