-- Runs every *_spec.lua next to this file: lua GearHerald/tests/run.lua. A spec fails by raising an error.
local print = print
local here = arg[0]:match("(.*)/") or "."
local failed = 0
for name in io.popen('ls "' .. here .. '"'):lines() do
	if name:match("_spec%.lua$") then
		local ok, err = pcall(dofile, here .. "/" .. name)
		print((ok and "ok   " or "FAIL ") .. name .. (ok and "" or ("\n     " .. tostring(err))))
		if not ok then failed = failed + 1 end
	end
end
os.exit(failed == 0 and 0 or 1)
