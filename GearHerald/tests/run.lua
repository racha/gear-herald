-- Runs every *_spec.lua next to this file, each in its own process so no spec sees another's globals or stubs:
-- lua GearHerald/tests/run.lua. A spec fails by raising an error (a non-zero exit).
local print = print
local here = arg[0]:match("(.*)/") or "."
local lua = arg[-1] or "lua"
local failed = 0
for name in io.popen('ls "' .. here .. '"'):lines() do
	if name:match("_spec%.lua$") then
		io.stdout:flush()
		-- Lua 5.1 returns the exit status (0); 5.2+ returns true on success.
		local status = os.execute('"' .. lua .. '" "' .. here .. "/" .. name .. '"')
		local ok = status == true or status == 0
		print((ok and "ok   " or "FAIL ") .. name)
		if not ok then failed = failed + 1 end
	end
end
os.exit(failed == 0 and 0 or 1)
