-- Turns the dev addon's SavedVariables into tools/harvest/wowf-<build>.tsv (contract: docs of tools/harvest/README.md).
-- Usage (Lua 5.4): lua tools/harvest-import.lua <GearHerald_Dev.lua SavedVariables file> [output dir]

local FIELDS = 14

local M = {}

-- Returns build, tsv text, row count. The file is code the game wrote; it runs in an empty environment.
function M.convert(text)
	local env = {}
	assert(load(text, "SavedVariables", "t", env))()

	local db = env.GearHeraldDevDB
	assert(type(db) == "table" and type(db.rows) == "table", "no GearHeraldDevDB.rows in the file")
	assert(type(db.build) == "string" and db.build:match("^%d+%.%d+%.%d+%.%d+$"), "missing or odd build: " .. tostring(db.build))

	local ids = {}
	for id, row in pairs(db.rows) do
		assert(math.type(id) == "integer" or (type(id) == "number" and id % 1 == 0), "odd id " .. tostring(id))
		assert(type(row) == "string", "row " .. id .. " is not a string")
		local _, tabs = row:gsub("\t", "")
		assert(tabs == FIELDS - 1, "row " .. id .. " has " .. (tabs + 1) .. " fields, want " .. FIELDS)
		ids[#ids + 1] = id
	end
	table.sort(ids)

	local out = {}
	for i, id in ipairs(ids) do out[i] = math.tointeger(id) .. "\t" .. db.rows[id] .. "\n" end
	return db.build, table.concat(out), #ids
end

if arg and arg[0] and arg[0]:find("harvest%-import%.lua$") then
	local path = arg[1]
	if not path then error("usage: lua tools/harvest-import.lua <SavedVariables file> [output dir]", 0) end

	local f = assert(io.open(path, "rb"), "cannot read " .. path)
	local text = f:read("a")
	f:close()

	local build, tsv, n = M.convert(text)
	local dir = arg[2] or ((arg[0]:match("^(.*)/[^/]*$") or ".") .. "/harvest")
	local target = dir .. "/wowf-" .. build .. ".tsv"
	local out = assert(io.open(target, "wb"), "cannot write " .. target)
	out:write(tsv)
	out:close()
	print(n .. " rows -> " .. target)
end

return M
