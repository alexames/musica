local unit = require 'llx.unit'
local llx = require 'llx'
local dynamics_module = require 'musica.dynamics'

local Dynamic = dynamics_module.Dynamic
local dynamics = dynamics_module.dynamics
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('DynamicTest', function()
  it('should look up piano by long name', function()
    expect(dynamics['piano'].volume).to.be_equal_to(0.4)
  end)

  it('should look up piano by short name', function()
    expect(dynamics['p'].volume).to.be_equal_to(0.4)
  end)

  it('should be equal when same dynamic', function()
    expect(dynamics['piano'] == dynamics['p']).to.be_truthy()
  end)

  it('should not be equal when different dynamics', function()
    expect(dynamics['piano'] == dynamics['forte']).to.be_falsy()
  end)

  it('should order piano less than forte', function()
    expect(dynamics['piano'] < dynamics['forte']).to.be_truthy()
  end)

  it('should not order forte less than piano', function()
    expect(dynamics['forte'] < dynamics['piano']).to.be_falsy()
  end)

  it('should order piano less than or equal to forte', function()
    expect(dynamics['piano'] <= dynamics['forte']).to.be_truthy()
  end)

  it('should order piano less than or equal to itself', function()
    expect(dynamics['piano'] <= dynamics['p']).to.be_truthy()
  end)

  it('should convert piano to string', function()
    expect(tostring(dynamics['piano'])).to.be_equal_to('Dynamic.p')
  end)

  it('should convert fortissimo to string', function()
    expect(tostring(dynamics['fortissimo'])).to.be_equal_to('Dynamic.ff')
  end)

  it('should order same volume by long_name then short_name', function()
    local a = Dynamic('custom_soft', 'cs', 0.4)
    local b = Dynamic('piano', 'p', 0.4)
    expect(a < b).to.be_truthy()
  end)

  it('should not order higher long_name before lower at same volume', function()
    local a = Dynamic('custom_soft', 'cs', 0.4)
    local b = Dynamic('piano', 'p', 0.4)
    expect(b < a).to.be_falsy()
  end)

  it('should order all dynamics from soft to loud', function()
    expect(dynamics['n'] < dynamics['pppp']).to.be_truthy()
    expect(dynamics['pppp'] < dynamics['ppp']).to.be_truthy()
    expect(dynamics['ppp'] < dynamics['pp']).to.be_truthy()
    expect(dynamics['pp'] < dynamics['p']).to.be_truthy()
    expect(dynamics['p'] < dynamics['mp']).to.be_truthy()
    expect(dynamics['mp'] < dynamics['mf']).to.be_truthy()
    expect(dynamics['mf'] < dynamics['f']).to.be_truthy()
    expect(dynamics['f'] < dynamics['ff']).to.be_truthy()
    expect(dynamics['ff'] < dynamics['fff']).to.be_truthy()
    expect(dynamics['fff'] < dynamics['ffff']).to.be_truthy()
  end)
end)

describe('Dynamics of volumes', function()
  it('should be the nearest', function()
    local dynamics = require 'musica.dynamics'
    expect(dynamics.dynamic_of_volume(0.62)).to.be_equal_to(
      dynamics.dynamics.mf)
    expect(dynamics.dynamic_of_volume(0.04)).to.be_equal_to(
      dynamics.dynamics.pppp)
    expect(dynamics.dynamic_of_volume(0)).to.be_equal_to(
      dynamics.dynamics.niente)
    expect(dynamics.dynamic_of_volume(1)).to.be_equal_to(
      dynamics.dynamics.ffff)
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
