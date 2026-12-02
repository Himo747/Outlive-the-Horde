--!strict
-- Pure stamina step (unit-tested). Drain while sprinting; regen after a delay;
-- a minimum threshold is required to start sprinting again.
local Stamina = {}

export type Cfg = {
	Max: number,
	Drain: number,
	Regen: number,
	RegenDelay: number,
	Restart: number,
}

export type State = {
	Value: number,
	RegenAt: number,
	Sprinting: boolean,
}

function Stamina.new(max: number): State
	return { Value = max, RegenAt = 0, Sprinting = false }
end

function Stamina.step(s: State, now: number, dt: number, want: boolean, cfg: Cfg): boolean
	if want and (s.Sprinting or s.Value >= cfg.Restart) and s.Value > 0 then
		s.Sprinting = true
		s.Value = math.max(0, s.Value - cfg.Drain * dt)
		s.RegenAt = now + cfg.RegenDelay
		if s.Value <= 0 then
			s.Sprinting = false
			s.Value = 0
		end
	else
		s.Sprinting = false
		if now >= s.RegenAt then
			s.Value = math.min(cfg.Max, s.Value + cfg.Regen * dt)
		end
	end
	return s.Sprinting
end

return Stamina
