local compat = require 'llx.compat'
local unit = require 'llx.unit'
local llx = require 'llx'
local timeline_module = require 'musica.timeline'

local Timeline = timeline_module.Timeline
local timeline_of = timeline_module.timeline_of
local main_file = llx.main_file

_ENV = unit.create_test_env(_ENV)

describe('Timeline', function()
  it('should hold each value until the next change', function()
    local timeline = Timeline{{8, 'c'}, {2, 'a'}, {4, 'b'}}
    expect(timeline:at(0)).to.be_nil()
    expect(timeline:at(2)).to.be_equal_to('a')
    expect(timeline:at(3.9)).to.be_equal_to('a')
    expect(timeline:at(4)).to.be_equal_to('b')
    expect(timeline:at(100)).to.be_equal_to('c')
  end)

  it('should replace a value set at the same time', function()
    local timeline = Timeline{{0, 'a'}}
    timeline:set(0, 'b')
    expect(compat.len(timeline)).to.be_equal_to(1)
    expect(timeline:at(0)).to.be_equal_to('b')
  end)

  it('should find a time however it was reached', function()
    expect(Timeline{{0.3, 'a'}}:at(0.1 + 0.2)).to.be_equal_to('a')
    expect(Timeline{{0.1 + 0.2, 'a'}}:at(0.3)).to.be_equal_to('a')
  end)

  it('should iterate in order', function()
    local text = ''
    for time, value in Timeline{{4, 'b'}, {0, 'a'}}:changes() do
      text = text .. time .. value
    end
    expect(text).to.be_equal_to('0a4b')
  end)

  it('should compare by changes', function()
    expect(Timeline{{0, 1}} == Timeline{{0, 1}}).to.be_truthy()
    expect(Timeline{{0, 1}} == Timeline{{0, 2}}).to.be_falsy()
    expect(Timeline{{0, 1}} == Timeline{{0, 1}, {1, 1}}).to.be_falsy()
  end)

  it('should reject a bad time or no value', function()
    expect(function() Timeline{{-1, 'a'}} end).to.throw()
    expect(function() Timeline{{'a', 0}} end).to.throw()
    expect(function() Timeline{{0}} end).to.throw()
  end)

  it('should wrap a single value', function()
    local timeline = Timeline{{1, 'a'}}
    expect(rawequal(timeline_of(timeline), timeline)).to.be_truthy()
    expect(timeline_of('a'):at(5)).to.be_equal_to('a')
    expect(timeline_of(nil):at(5)).to.be_nil()
  end)
end)

if main_file() then
  os.exit(unit.run_unit_tests() == 0 and 0 or 1)
end
