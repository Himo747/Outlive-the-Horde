#!/usr/bin/env bash
# Format + sourcemap + strict type check + lint. Run from this directory.
# Sourcemaps and builds both places (lobby is default.project.json).
set -e
export PATH="$HOME/bin:$PATH"
stylua src tests tools
analyze() {
	local map="$1"
	shift
	local out
	out=$(luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap="$map" "$@" 2>&1 | grep -v "^\[INFO\]\|^\[WARN\]" || true)
	if [ -n "$out" ]; then
		echo "$out"
		echo "TYPE CHECK FAILED ($map)"
		exit 1
	fi
}
# Regenerate the static Studio placement guides (deterministic; diff shows if Config changed).
if command -v lune >/dev/null 2>&1; then
	lune run tools/gen-guides > /dev/null
fi
rojo sourcemap default.project.json -o sourcemap.json
# Raid server scripts are not in the lobby sourcemap; modules are (in-place fallback).
analyze sourcemap.json src/lobby src/shared src/raid/modules
rojo sourcemap raid.project.json -o sourcemap-raid.json
analyze sourcemap-raid.json src/raid src/shared
selene src
# luau-lsp misses some deprecated *methods* inside a sourcemap project, so scan for known ones.
if grep -rnE '(^|[^.:_[:alnum:]])(wait|spawn|delay)\(|CreateHumanoidModelFromDescription\(|CreateHumanoidModelFromUserId\(|Humanoid[A-Za-z]*:LoadAnimation|:PlayEmote\(|BodyVelocity|BodyPosition|BodyGyro|ContextActionService|ProcessReceipt|GetHumanoidDescriptionFrom[A-Za-z]*\(|FindPartOnRay|\.Touched:Wait' src; then
	echo "DEPRECATED API FOUND (see above)"
	exit 1
fi
rojo build default.project.json -o /tmp/ze-lobby.rbxlx
rojo build raid.project.json -o /tmp/ze-raid.rbxlx
echo "built lobby + raid"
if command -v lune >/dev/null 2>&1; then
	lune run tests/unit > /tmp/ze-unit.log 2>&1 || { tail -20 /tmp/ze-unit.log; echo "TEST FAILED: unit"; exit 1; }
	tail -1 /tmp/ze-unit.log
fi
