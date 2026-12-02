-- Run: lune run tests/unit   (from the project root). Pure-logic tests: no engine needed.
-- No gameplay modules yet (see DESIGN.md). This file exists so check.sh has a target.
local failures, passes = 0, 0
print(string.format("%d unit checks passed, %d failed", passes, failures))
if failures > 0 then
	error("unit tests failed", 0)
end
