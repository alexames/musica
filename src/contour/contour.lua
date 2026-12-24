-- Copyright 2024 Alexander Ames <Alexander.Ames@gmail.com>

--- Contour: the abstract type for a declarative melodic shape.
--
-- A Contour describes *movement* (rise to a peak then fall; step up to a
-- target; repeat one degree; turn around a center) without committing to
-- absolute pitches. Subclasses in `musica.contour.vocabulary` name the common
-- shapes.
--
-- A Contour can:
--   * realize(frame)         -> Figure         (when fully specified)
--   * score(melody[, frame]) -> number (0=fit) (classify an existing melody)
--   * match(melody[, frame, tol]) -> bool, score
--   * to_rule([frame])       -> Rule           (generate melodies of the shape)
--   * a .. b                 -> ContourSequence (compose into a phrase)
--
-- Realization reuses the very same primitives the toolkit gestures use
-- (`melodic.scale_walk` + `stamper.scale_stamper`), so a realized contour is
-- byte-identical to the hand-written builder it replaces.
-- @module musica.contour.contour

local llx = require 'llx'
local compat = require 'llx.compat'
local analysis = require 'musica.contour.analysis'
local direction = require 'musica.direction'
local stamper = require 'musica.stamper'

local _ENV, _M = llx.environment.create_module_environment()

local class = llx.class
local Direction = direction.Direction
local directional_contour = analysis.directional_contour
local scale_stamper = stamper.scale_stamper
local slot_count = stamper.slot_count

--- The Z3 constraint that a pitch moves in a direction from the last.
-- @tparam z3.expr from
-- @tparam z3.expr to
-- @tparam Direction towards
-- @treturn z3.expr
function moves(from, to, towards)
  if towards == Direction.up then return to:gt(from) end
  if towards == Direction.down then return to:lt(from) end
  return to:eq(from)
end

--- Abstract base class. Subclasses MUST override `indices` (for realize) and
-- SHOULD provide either `directions` (a per-step Direction template for the
-- default scorer) or override `score` directly.
-- @type Contour
Contour = class 'Contour' {
  __init = function(self, args)
    args = args or {}
    self.name = args.name or 'contour'
    -- Shape parameters in degree space. Not every subclass uses every field;
    -- they are stored uniformly so frames and contours can fall back to one
    -- another (`self.from or frame.anchor`).
    self.from = args.from
    self.to = args.to or args.target
    self.peak = args.peak
    self.degree = args.degree
    self.direction = args.direction
    self.length = args.length
    self.step = args.step
    self.spec_indices = args.indices
    self.min_leap = args.min_leap
  end,

  --- Resolve this shape to a list of scale indices for the given frame.
  -- @tparam Contour self
  -- @tparam ContourFrame frame
  -- @treturn table List of scale indices
  indices = function(self, frame)
    error('Contour:indices must be overridden in subclass', 2)
  end,

  --- Optional per-step Direction template of length n used by the default
  -- scorer. Entry 1 corresponds to the first note (no incoming motion) and is
  -- usually a wildcard (nil). Any nil entry is a wildcard. Return nil to signal
  -- that the subclass overrides score() instead. The frame is passed so a
  -- subclass can resolve degrees it takes from the frame rather than itself.
  -- @treturn table|nil
  directions = function(self, n, frame)
    return nil
  end,

  --- True if `frame` carries enough to realize this contour into notes.
  -- @treturn boolean, string|nil
  is_realizable = function(self, frame)
    if not frame or not frame.scale then
      return false, 'frame.scale is required'
    end
    if not frame.rhythm then return false, 'frame.rhythm is required' end
    return true
  end,

  --- Raise unless a shape of `count` notes fills the frame's rhythm. Dropping
  -- or repeating notes to fit would make a different shape.
  _check_fit = function(self, count, frame)
    local slots = slot_count(frame.rhythm)
    if count ~= slots then
      error(compat.format('Contour:realize: %s has %d notes but the rhythm'
        .. ' has %d', self.name, count, slots), 3)
    end
  end,

  --- Realize into a Figure. Reuses scale_stamper so output matches the
  -- equivalent hand-written gesture exactly. Raises when the shape and the
  -- rhythm differ in length, except for a pedal, which fills any rhythm.
  -- @treturn Figure
  realize = function(self, frame)
    local frame_module = require 'musica.contour.frame'
    frame = frame_module.as_frame(frame)
    local ok, err = self:is_realizable(frame)
    if not ok then error('Contour:realize: ' .. err, 2) end
    local indices = self:indices(frame)
    if not self.repeats then self:_check_fit(#indices, frame) end
    return scale_stamper{
      scale = frame.scale,
      indices = indices,
      rhythm = frame.rhythm,
      volume = frame.volume,
      duration = frame.duration,
    }
  end,

  --- Score how well `melody` fits this shape. 0 is a perfect fit; larger is
  -- worse (the fraction of comparable steps that disagree with the template).
  -- A subclass whose shape always has the same number of notes sets
  -- `note_count`; each note missing or left over then counts as a mismatch.
  -- @tparam table melody array of notes (with .pitch)
  -- @treturn number
  score = function(self, melody, frame)
    local expected = self:directions(#melody, frame)
    if not expected then
      error('Contour:score: subclass provides neither directions()'
        .. ' nor score()', 2)
    end
    local actual = directional_contour(melody)
    local comparable, mismatches = 0, 0
    for i = 1, #actual do
      local want = expected[i]
      if want ~= nil then
        comparable = comparable + 1
        if actual[i] ~= want then mismatches = mismatches + 1 end
      end
    end
    if self.note_count then
      local difference = math.abs(#melody - self.note_count)
      comparable = comparable + difference
      mismatches = mismatches + difference
    end
    if comparable == 0 then return 0 end
    return mismatches / comparable
  end,

  --- True if the melody fits within tolerance (default exact). Also returns the
  -- score, so callers can rank.
  -- @treturn boolean, number
  match = function(self, melody, frame, tol)
    local s = self:score(melody, frame)
    return s <= (tol or 0), s
  end,

  --- Whether a melody of n notes can be scored at all. Only a sequence, which
  -- splits a melody by the lengths in its frames, rejects any.
  -- @treturn boolean
  accepts_length = function(self, n, frame)
    return true
  end,

  --- The Z3 constraint that `pitches` has this shape: satisfied exactly by the
  -- melodies that score 0. A subclass that overrides score() overrides this.
  -- @tparam GenerationContext ctx
  -- @tparam List pitches Z3 variables, one for each note
  -- @tparam[opt] ContourFrame frame
  -- @treturn z3.expr|nil The constraint, or nil when every melody fits
  constrain = function(self, ctx, pitches, frame)
    if self.note_count and #pitches ~= self.note_count then
      return ctx:never()
    end
    local expected = self:directions(#pitches, frame)
    if not expected then
      error('Contour:constrain: subclass provides neither directions()'
        .. ' nor constrain()', 2)
    end
    local constraints = llx.List{}
    for i = 2, #pitches do
      if expected[i] ~= nil then
        constraints:insert(
          moves(pitches[i - 1], pitches[i], expected[i]))
      end
    end
    return ctx:all(constraints)
  end,

  --- Make a generation Rule, so that a Generator can produce melodies of this
  -- shape. Needs the z3 binding.
  -- @tparam[opt] ContourFrame frame Context for the shape, as for score()
  -- @treturn ContourRule
  to_rule = function(self, frame)
    local contour_rule = require 'musica.generation.rules.contour'
    return contour_rule.ContourRule{contour = self, frame = frame}
  end,

  --- Compose two contours into a phrase. `arc .. turn .. fall`.
  __concat = function(left, right)
    local sequence = require 'musica.contour.sequence'
    return sequence.concat(left, right)
  end,

  __tostring = function(self)
    return compat.format('Contour<%s>', self.name)
  end,
}

--- Shared helper for subclasses: a Direction template with a wildcard first
-- entry and `dir` for every following step.
-- @treturn table
function uniform_directions(n, dir)
  local template = {}
  for i = 2, n do template[i] = dir end
  return template
end

--- Shared helper for subclasses: the Direction from one degree to another.
-- @treturn Direction
function direction_between(from, to)
  if to > from then return Direction.up end
  if to < from then return Direction.down end
  return Direction.same
end

--- Shared helper for shapes of any length: the number of notes to make, from
-- the contour, the frame, or the room in the frame's rhythm.
-- @treturn number|nil
function length_of(contour, frame)
  return contour.length or (frame and frame.length)
    or (frame and frame.rhythm and slot_count(frame.rhythm))
end

return _M
