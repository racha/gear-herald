-- tools/make_news.py on a fixture changelog, and --check on the real one: lua GearHerald/tests/news_spec.lua
local here = (arg and arg[0] or ""):match("^(.*)[/\\]") or "."
local root = here .. "/../.."
local probe = io.open(root .. "/tools/make_news.py")
if not probe then return print("news_spec: skipped, tools/ absent") end
probe:close()
local tool = 'python3 -I "' .. root .. '/tools/make_news.py" '

local FIXTURE = [[
# Changelog

## Unreleased

- Not out yet.

## v1.2.0 — 2026-12-01

### New
Intro line
  joined to it.
- **Bold lead:** a bullet with `code`, *italic* and a [link](https://example.com).
  - A nested bullet | with a pipe.
<!-- news: skip -->
- Hidden bullet.
  continued, also hidden.
- Kept "quoted" \ bullet.

### Internal
- Refactor nobody sees.

<!-- news: skip -->
### Secret section
- Also gone.

## 1.1.0 - 2026-11-20

### Tests
- Only tests.

## 1.0.0-beta.2 – Unreleased

- Beta line.
]]

local src, out = os.tmpname(), os.tmpname()
local f = assert(io.open(src, "w"))
f:write(FIXTURE)
f:close()
local function run(args) return os.execute(tool .. args .. " >/dev/null") end
local function ok(code) return code == true or code == 0 end

assert(ok(run('"' .. src .. '" "' .. out .. '"')), "generator failed")
local ns = {}
assert(loadfile(out))("GearHerald", ns)
local news = ns.NEWS
assert(#news == 2, "Unreleased and the tests-only 1.1.0 are dropped")

local v = news[1]
assert(v.version == "1.2.0" and v.date == "2026-12-01")
local want = {
	{ "h", "New" },
	{ "p", "Intro line joined to it." },
	{ "b", "|cffffd200Bold lead:|r a bullet with code, italic and a link.", 1 },
	{ "b", "A nested bullet || with a pipe.", 2 },
	{ "b", 'Kept "quoted" \\ bullet.', 1 },
}
assert(#v.blocks == #want, "blocks: " .. #v.blocks)
for i, block in ipairs(want) do
	for k = 1, 3 do assert(v.blocks[i][k] == block[k], ("block %d.%d: %s"):format(i, k, tostring(v.blocks[i][k]))) end
end
assert(news[2].version == "1.0.0-beta.2" and news[2].date == "" and news[2].blocks[1][2] == "Beta line.")

-- --check: up to date passes, a stale file fails.
assert(ok(run('"' .. src .. '" "' .. out .. '" --check')))
f = assert(io.open(out, "a"))
f:write("-- edited\n")
f:close()
assert(not ok(run('"' .. src .. '" "' .. out .. '" --check')), "--check catches a stale file")
os.remove(src)
os.remove(out)

assert(ok(run('"' .. root .. '/CHANGELOG.md" "' .. root .. '/GearHerald/News.lua" --check')), "News.lua is stale: run tools/make_news.py")

io.stdout:write("news_spec: all checks passed\n")
