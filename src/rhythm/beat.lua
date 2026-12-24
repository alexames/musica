-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Times and durations in beats.
-- A beat is a quarter note. Lua numbers cannot hold a third of a beat, so sums
-- of durations miss the times that they should meet by a tiny amount, and
-- comparing them fails. exact_beats undoes that, and everything in musica that
-- adds times up uses it: twelve triplet eighths end at 4, not near it.
-- @module musica.beat

local llx = require 'llx'

local _ENV, _M = llx.environment.create_module_environment()

--- Parts of a beat that times are held to. It divides evenly by 256, 9, 5 and
-- 7, and so by the resolution of nearly every MIDI file.
local PARTS_PER_BEAT = 80640

-- Far more than rounding errors, and far less than a part of a beat.
local ROUNDING_ERROR = 1e-9

--- Returns the number that stands for a time in beats.
-- A time within a rounding error of a musical one, such as a sum of thirds,
-- becomes the nearest number to it: the same one that `1 / 3` or `4` gives. Any
-- other time, as in expressive playing, is returned as it is.
-- @tparam number beats
-- @treturn number
-- @usage
-- exact_beats(0.1 + 0.2) == 0.3  -- true
function exact_beats(beats)
  if beats % 1 == 0 then return beats end
  local nearest = math.floor(beats * PARTS_PER_BEAT + 0.5) / PARTS_PER_BEAT
  if math.abs(nearest - beats) < ROUNDING_ERROR then return nearest end
  return beats
end

return _M
