-- Offline tests for the build-cursor altitude line. Run from anywhere:
--   luajit tests/run.lua
-- The game globals the script expects (api, ug_require, _, debugPrint) are
-- stubbed with just enough behaviour.

local root = (arg and arg[0] or "tests/run.lua"):match("^(.*)/tests/[^/]*$") or "."

local loaders = package.loaders or package.searchers
table.insert(loaders, 2, function(name)
	local rel = name:match("^hummer_construction_altitude_tooltip::/(.*)$")
	if rel then return assert(loadfile(root .. "/content/" .. rel)) end
end)

local failures, passes = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passes = passes + 1
		print("PASS " .. name)
	else
		failures = failures + 1
		print("FAIL " .. name .. "\n     " .. tostring(err))
	end
end
local function eq(a, b, msg)
	if a ~= b then error((msg or "values differ") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end
end
local function near(a, b, msg)
	if type(a) ~= "number" or math.abs(a - b) > 1e-6 then
		error((msg or "not near") .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2)
	end
end

------------------------------------------------------------------------
-- cht_proposal.script.lua: the pure part (the 40456 port is further down)
------------------------------------------------------------------------
local core = require "hummer_construction_altitude_tooltip::/gui/cht_proposal.script.lua"

test("placementAltitude: first known origin wins", function()
	near(core.placementAltitude({ 38.86, 50 }), 38.86)
	near(core.placementAltitude({ false, false, -4.1 }), -4.1)
end)

test("placementAltitude: empty / unknown / NaN / inf give nil", function()
	eq(core.placementAltitude(nil), nil)
	eq(core.placementAltitude({}), nil)
	eq(core.placementAltitude({ false }), nil)
	eq(core.placementAltitude({ 0 / 0 }), nil)
	eq(core.placementAltitude({ math.huge }), nil)
	eq(core.placementAltitude({ "12" }), nil)
end)

test("formatAltitude: plain metres, one decimal, negatives, no -0.0", function()
	eq(core.formatAltitude("標高", 38.864), "標高: 38.9 m")
	eq(core.formatAltitude("標高", -4.1), "標高: -4.1 m")
	eq(core.formatAltitude("標高", -0.01), "標高: 0.0 m")
end)

test("formatAltitude: uses the game formatter, falls back when it fails", function()
	local seen
	local fmt = function(v, d) seen = d; return string.format("%.1f m*", v) end
	eq(core.formatAltitude("標高", 12.34, fmt), "標高: 12.3 m*")
	eq(seen, 1)
	eq(core.formatAltitude("標高", 2, function() error("x") end), "標高: 2.0 m")
	eq(core.formatAltitude("標高", 2, function() return nil end), "標高: 2.0 m")
	eq(core.formatAltitude("標高", 2, function() return "" end), "標高: 2.0 m")
end)

test("label: translation, missing key echo, error and non-function", function()
	eq(core.label(function() return "標高" end, "cht_altitude", "Altitude"), "標高")
	eq(core.label(function(k) return k end, "cht_altitude", "Altitude"), "Altitude")
	eq(core.label(function() error("x") end, "cht_altitude", "Altitude"), "Altitude")
	eq(core.label(nil, "cht_altitude", "Altitude"), "Altitude")
end)

test("appendLine: copies, never mutates the input", function()
	local base = { "Reputation: -1%" }
	local out = core.appendLine(base, "標高: 1.0 m")
	eq(#base, 1)
	eq(#out, 2)
	eq(out[2], "標高: 1.0 m")
	eq(#core.appendLine(nil, nil), 0)
end)

------------------------------------------------------------------------
-- road / track line: the pure part
------------------------------------------------------------------------
local function v3(x, y, z) return { x = x, y = y, z = z } end
-- segments as edgeEnd takes them
local function S(n0, n1, p0, p1) return { n0 = n0, n1 = n1, p0 = p0, p1 = p1 } end

test("edgeEnd: the mouse picks the nearest free end", function()
	-- existing node 5 at z 10, new node -1 at z 20
	local segs = { S(5, -1, v3(0, 0, 10), v3(100, 0, 20)) }
	local added = { [-1] = v3(100, 0, 20) }
	near(core.edgeEnd(segs, added, { x = 2, y = 1 }).z, 10)
	near(core.edgeEnd(segs, added, { x = 95, y = 0 }).z, 20)
end)

test("edgeEnd: no mouse prefers an added node over an existing one", function()
	-- the drag started on an existing road (node 5): its node is listed last
	local segs = { S(-1, 5, v3(100, 0, 20), v3(0, 0, 10)) }
	near(core.edgeEnd(segs, { [-1] = v3(100, 0, 20) }).z, 20)
end)

test("edgeEnd: split segments, inner nodes are not ends", function()
	local segs = { S(5, -1, v3(0, 0, 10), v3(50, 0, 15)), S(-1, -2, v3(50, 0, 15), v3(100, 0, 20)) }
	local added = { [-1] = v3(50, 0, 15), [-2] = v3(100, 0, 20) }
	near(core.edgeEnd(segs, added).z, 20)
	-- the mouse on the inner node still gets one of the two ends
	local z = core.edgeEnd(segs, added, { x = 50, y = 0 }).z
	assert(z == 10 or z == 20, "an end, not the inner node: " .. tostring(z))
end)

test("edgeEnd: both ends added, no mouse: the last segment's end side", function()
	local segs = { S(-1, -2, v3(0, 0, 3), v3(50, 0, 7)) }
	near(core.edgeEnd(segs, { [-1] = v3(0, 0, 3), [-2] = v3(50, 0, 7) }).z, 7)
end)

test("edgeEnd: positions missing on the segment come from the added nodes", function()
	local segs = { S(5, -1, nil, nil) }
	near(core.edgeEnd(segs, { [-1] = v3(10, 0, 42) }).z, 42)
end)

test("edgeEnd: ends without a position are skipped", function()
	local segs = { S(5, -1, v3(0, 0, 10), nil) }
	-- -1 is added but its position did not read (false)
	near(core.edgeEnd(segs, { [-1] = false }).z, 10)
	eq(core.edgeEnd({ S(5, 6, nil, nil) }, {}), nil)
end)

test("edgeEnd: nil, empty, a loop and missing node ids", function()
	eq(core.edgeEnd(nil, nil), nil)
	eq(core.edgeEnd({}, {}), nil)
	-- a closed loop has no free end: every end is a candidate
	local loop = { S(-1, -2, v3(0, 0, 1), v3(1, 0, 2)), S(-2, -1, v3(1, 0, 2), v3(0, 0, 1)) }
	local z = core.edgeEnd(loop, { [-1] = v3(0, 0, 1), [-2] = v3(1, 0, 2) }).z
	assert(z == 1 or z == 2)
	-- no ids: each end on its own
	near(core.edgeEnd({ S(nil, nil, v3(0, 0, 4), v3(9, 0, 8)) }, {}, { x = 0, y = 0 }).z, 4)
	near(core.edgeEnd({ S(nil, nil, v3(0, 0, 4), v3(9, 0, 8)) }, {}).z, 8)
end)

test("edgeEnd: a mouse that is not two numbers is ignored", function()
	local segs = { S(5, -1, v3(0, 0, 10), v3(100, 0, 20)) }
	local added = { [-1] = v3(100, 0, 20) }
	near(core.edgeEnd(segs, added, { x = 0 / 0, y = 0 }).z, 20)
	near(core.edgeEnd(segs, added, { x = "0", y = 0 }).z, 20)
	near(core.edgeEnd(segs, added, {}).z, 20)
end)

test("edgeLineWanted: only a readable 'hide' hides the line", function()
	local id = core.MOD_ID
	eq(core.edgeLineWanted(nil), true)
	eq(core.edgeLineWanted({}), true)
	eq(core.edgeLineWanted({ [id] = {} }), true)
	eq(core.edgeLineWanted({ [id] = { edge_line = 1 } }), true)
	eq(core.edgeLineWanted({ [id] = { edge_line = 2 } }), false)
	eq(core.edgeLineWanted({ [id] = { edge_line = "2" } }), false, "a numeric string")
	eq(core.edgeLineWanted({ [id] = { edge_line = "x" } }), true)
	eq(core.edgeLineWanted({ [id] = { edge_line = 7 } }), true)
	eq(core.edgeLineWanted({ other = { edge_line = 2 } }), true)
	eq(core.edgeLineWanted("x"), true)
	-- userdata-like results: indexed through metatables, throws ignored
	local mine = setmetatable({}, { __index = function(_, k) if k == "edge_line" then return 2 end end })
	eq(core.edgeLineWanted(setmetatable({}, { __index = function(_, k) if k == id then return mine end end })), false)
	eq(core.edgeLineWanted(setmetatable({}, { __index = function() error("restricted") end })), true)
end)

test("edgeEnd: with the mouse, an end snapped onto the middle of a road is chosen", function()
	-- new segment -1 -> -2; -2 splits road 5..6 into 5..-2 and -2..6
	local segs = {
		S(-1, -2, v3(0, 0, 10), v3(100, 0, 30)),
		S(5, -2, v3(100, -50, 40), v3(100, 0, 30)),
		S(-2, 6, v3(100, 0, 30), v3(100, 50, 50)),
	}
	local added = { [-1] = v3(0, 0, 10), [-2] = v3(100, 0, 30) }
	near(core.edgeEnd(segs, added, { x = 99, y = 1 }).z, 30)
	near(core.edgeEnd(segs, added, { x = 1, y = 0 }).z, 10)
end)

test("mousePosition: no api.gui, off the terrain, a throw, a vector", function()
	local saved = _G.api
	_G.api = nil
	local p, why = core.mousePosition()
	eq(p, nil); eq(why, "nogui")
	_G.api = { gui = { mouse = { hasTerrainPosition = function() return false end } } }
	p, why = core.mousePosition()
	eq(p, nil); eq(why, "offterrain")
	_G.api = { gui = { mouse = { hasTerrainPosition = function() error("x") end } } }
	p, why = core.mousePosition()
	eq(p, nil); eq(why, "error")
	_G.api = { gui = { mouse = { hasTerrainPosition = function() return true end,
		getTerrainPosition = function() return "nope" end } } }
	p, why = core.mousePosition()
	eq(p, nil); eq(why, "badpos")
	_G.api = { gui = { mouse = { hasTerrainPosition = function() return true end,
		getTerrainPosition = function() return v3(3, 4, 5) end } } }
	p = core.mousePosition()
	eq(p.x, 3); eq(p.y, 4)
	_G.api = saved
end)

test("readEdges: native vectors first, the converted lists when they fail", function()
	local function vec(t) return { size = function() return #t end, at = function(_, i) return t[i] end } end
	local segN = { comp = { node0 = 1, node1 = -1, position0 = v3(0, 0, 1), position1 = v3(1, 0, 2) } }
	local nodeN = { entity = -1, comp = { position = v3(1, 0, 2) } }
	local street = setmetatable({ addedSegments_native = vec({ segN }), addedNodes_native = vec({ nodeN }) },
		{ __index = function(_, k) error("converted " .. k .. " must not be read") end })
	local segs, added = core.readEdges({ proposal = street })
	eq(#segs, 1); eq(segs[1].n1, -1); near(segs[1].p1.z, 2); near(added[-1].z, 2)
	local bad = { size = function() error("no") end }
	segs, added = core.readEdges({ proposal = { addedSegments_native = bad, addedSegments = { segN }, addedNodes = { nodeN } } })
	eq(#segs, 1); near(added[-1].z, 2)
	segs = core.readEdges(nil); eq(#segs, 0)
	segs = core.readEdges({}); eq(#segs, 0)
	segs = core.readEdges({ proposal = {} }); eq(#segs, 0)
	-- an unreadable segment is skipped, a non-number position dropped
	local throws = setmetatable({}, { __index = function() error("restricted") end })
	segs = core.readEdges({ proposal = { addedSegments = { throws, { comp = { node0 = 1, node1 = 2, position0 = v3(0, 0, "x") } } } } })
	eq(#segs, 1); eq(segs[1].p0, nil)
end)

------------------------------------------------------------------------
-- cht.script.lua glue (stubbed engine)
------------------------------------------------------------------------
local logs = {}
_G.debugPrint = function(s) logs[#logs + 1] = s end
local ja = { cht_altitude = "標高" }
_G._ = function(k) return ja[k] or k end
-- no api.util.formatAltitude: glue falls back to plain metres
_G.api = { type = { Vec3f = { new = function(x, y, z) return { x = x, y = y, z = z } end } } }

local function transfAt(z)
	return { transformPosition = function(self, v) return { x = v.x, y = v.y, z = v.z + z } end }
end

local cru = {}
cru.getActionParams = function(kind)
	local action = { getProposalStringsFn = function() return { "Reputation: -2%" } end }
	if kind == "construction" then
		action.constructionBuilder = {}
	elseif kind == "nofn" then
		action.constructionBuilder = {}
		action.getProposalStringsFn = nil
	elseif kind == "throws" then
		action.constructionBuilder = {}
		action.getProposalStringsFn = function() error("base failed") end
	elseif kind == "track" then
		action.trackEdgeBuilder = {}
	elseif kind == "street" then
		action.streetEdgeBuilder = {}
	elseif kind == "other" then
		action.bulldozer = {}
	end
	return { constructionActionParams = action }
end
_G.ug_require = function(path)
	if path == "::/gui/construction/construction_react_util.tl" then return cru end
	error("unexpected ug_require " .. path)
end

local chunk = assert(loadfile(root .. "/content/gui/cht.script.lua"))
chunk()
local exports = data()
exports.prepare(nil)

local function proposalAt(...)
	local toAdd = {}
	for i, z in ipairs({ ... }) do toAdd[i] = { transf = transfAt(z) } end
	return { toAdd = toAdd }, { toAddData = {} }
end

local function strings(kind, p, d)
	return cru.getActionParams(kind).constructionActionParams.getProposalStringsFn(p, d)
end

test("glue: construction tooltip gets the altitude after base lines", function()
	local s = strings("construction", proposalAt(38.864))
	eq(#s, 2)
	eq(s[1], "Reputation: -2%")
	eq(s[2], "標高: 38.9 m")
end)

test("glue: raised/lowered preview shows the shifted origin (slider)", function()
	-- in game: origin z 1.55 -> -1.10 -> -4.10 for slider 0, -3, -6
	eq(strings("construction", proposalAt(1.55))[2], "標高: 1.6 m")
	eq(strings("construction", proposalAt(-1.10))[2], "標高: -1.1 m")
	eq(strings("construction", proposalAt(-4.10))[2], "標高: -4.1 m")
end)

test("glue: template uses the first construction's origin", function()
	eq(strings("construction", proposalAt(10, 30, 5))[2], "標高: 10.0 m")
end)

test("glue: game formatter is used when api.util.formatAltitude exists", function()
	api.util = { formatAltitude = function(v, d) return string.format("%.1f m (game)", v) end }
	local s = strings("construction", proposalAt(7))
	api.util = nil
	eq(s[2], "標高: 7.0 m (game)")
end)

test("glue: native first entry is preferred over the converted list", function()
	local native = { size = function() return 1 end, at = function(self, i) return { transf = transfAt(21) } end }
	local p = setmetatable({ toAdd_native = native }, { __index = function(_, k)
		if k == "toAdd" then error("converted list must not be read") end
	end })
	eq(strings("construction", p)[2], "標高: 21.0 m")
end)

test("glue: an empty native list is not indexed", function()
	local native = { size = function() return 0 end, at = function() error("at() on an empty vector") end }
	local s = strings("construction", { toAdd_native = native, toAdd = {} })
	eq(#s, 1)
end)

test("glue: failing native access falls back to the converted list", function()
	local native = { at = function() error("out of range") end }
	local p = { toAdd_native = native, toAdd = { { transf = transfAt(4) } } }
	eq(strings("construction", p)[2], "標高: 4.0 m")
end)

test("glue: throwing api.util lookup still shows plain metres", function()
	local saved = api
	_G.api = setmetatable({ type = saved.type }, { __index = function(_, k)
		if k == "util" then error("restricted") end
	end })
	local s = strings("construction", proposalAt(6))
	_G.api = saved
	eq(s[2], "標高: 6.0 m")
end)

test("glue: formatter returning a non-string falls back", function()
	api.util = { formatAltitude = function() return 42 end }
	local s = strings("construction", proposalAt(6))
	api.util = nil
	eq(s[2], "標高: 6.0 m")
end)

local function edgeProposal(segs, nodes)
	return { toAdd = {}, proposal = { addedSegments = segs, addedNodes = nodes or {} } }, {}
end
local function seg(n0, n1, p0, p1) return { comp = { node0 = n0, node1 = n1, position0 = p0, position1 = p1 }, type = 0 } end
local function node(id, p) return { entity = id, comp = { position = p } } end
-- from existing node 5 (z 10) to a new end -1 (z 20)
local function dragged()
	return edgeProposal({ seg(5, -1, v3(0, 0, 10), v3(100, 0, 20)) }, { node(-1, v3(100, 0, 20)) })
end

test("glue: track and street tools get the dragged end's altitude after base lines", function()
	for _, kind in ipairs({ "track", "street" }) do
		local s = strings(kind, dragged())
		eq(#s, 2, kind); eq(s[1], "Reputation: -2%"); eq(s[2], "標高: 20.0 m", kind)
	end
end)

test("glue: GUI-state mouse picks the end under it", function()
	local saved = api.gui
	api.gui = { mouse = { hasTerrainPosition = function() return true end,
		getTerrainPosition = function() return v3(1, 1, 0) end } }
	local s = strings("street", dragged())
	api.gui = saved
	eq(s[2], "標高: 10.0 m")
end)

test("glue: an edge tool with nothing added keeps only base lines", function()
	eq(#strings("street", edgeProposal({}, {})), 1)
	eq(#strings("street", { toAdd = {} }), 1)
	eq(#strings("track", nil), 1)
end)

test("glue: a proposal with a construction keeps the building line", function()
	local p = edgeProposal({ seg(5, -1, v3(0, 0, 10), v3(100, 0, 20)) })
	p.toAdd = { { transf = transfAt(33) } }
	eq(strings("construction", p)[2], "標高: 33.0 m")
	eq(#strings("construction", p), 2)
end)

test("glue: nothing to add keeps only base lines", function()
	eq(#strings("construction", { toAdd = {} }, {}), 1)
	eq(#strings("construction", nil, nil), 1)
end)

test("glue: an engine error is swallowed and logged once", function()
	local bad = setmetatable({}, { __index = function() error("restricted") end })
	local before = #logs
	eq(#strings("construction", bad, bad), 1)
	eq(#strings("construction", bad, bad), 1)
	eq(#logs, before + 1)
	assert(logs[#logs]:find("altitude line failed", 1, true))
end)

test("glue: transf without transformPosition reads index 15", function()
	local t = {}; t[15] = 50
	eq(strings("construction", { toAdd = { { transf = t } } })[2], "標高: 50.0 m")
end)

test("glue: unreadable transf entries are skipped", function()
	local bad = setmetatable({}, { __index = function() error("restricted") end })
	eq(strings("construction", { toAdd = { { transf = bad }, { transf = transfAt(3) } } })[2], "標高: 3.0 m")
	eq(#strings("construction", { toAdd = { {} } }), 1)
end)

test("glue: base strings fn missing is tolerated", function()
	local s = strings("nofn", proposalAt(8))
	eq(#s, 1)
	eq(s[1], "標高: 8.0 m")
end)

test("glue: install is idempotent (second prepare does not double-wrap)", function()
	exports.prepare(nil)
	eq(#strings("construction", proposalAt(5)), 2)
end)

test("glue: an error in the wrapped base fn propagates (not ours to hide)", function()
	local ok, err = pcall(strings, "throws", proposalAt(5))
	eq(ok, false)
	assert(tostring(err):find("base failed", 1, true))
end)

test("glue: another mod wrapping after us keeps both lines", function()
	local ours = cru.getActionParams
	cru.getActionParams = function(...)
		local res = ours(...)
		local a = res.constructionActionParams
		local inner = a.getProposalStringsFn
		a.getProposalStringsFn = function(p, d)
			local t = inner(p, d)
			t[#t + 1] = "Other mod line"
			return t
		end
		return res
	end
	local s = strings("construction", proposalAt(9))
	cru.getActionParams = ours
	eq(#s, 3)
	eq(s[2], "標高: 9.0 m")
	eq(s[3], "Other mod line")
end)

-- A fresh install (new modules, new chunk) from its very first prepare:
-- a working install and normal tooltip lines must log nothing at all.
test("a working install and its tooltip lines log nothing", function()
	local before = #logs
	local fresh = { getActionParams = cru.getActionParams }
	local savedRequire = _G.ug_require
	_G.ug_require = function() return fresh end
	local c = assert(loadfile(root .. "/content/gui/cht.script.lua"))
	c()
	data().prepare(nil)
	_G.ug_require = savedRequire
	local a = fresh.getActionParams("construction").constructionActionParams
	a.getProposalStringsFn(proposalAt(12))
	a.getProposalStringsFn(proposalAt(13))
	eq(#logs, before)
	-- the timing log used os.clock (process CPU time); keep it out
	local f = assert(io.open(root .. "/content/gui/cht.script.lua"))
	local src = f:read("*a")
	f:close()
	assert(not src:find("os.clock", 1, true), "os.clock in the script")
end)

------------------------------------------------------------------------
-- 40456: getProposalStringsFn gave way to getProposalStringsScript (a
-- ResName "file.script@fn"). The engine calls that script in a Lua state of
-- its own: the tests call a fresh instance of cht_proposal.script.lua,
-- loaded apart from the GUI's, where any global assignment fails.
------------------------------------------------------------------------
local PROPOSAL_FILE = root .. "/content/gui/cht_proposal.script.lua"
local SELF = "hummer_construction_altitude_tooltip::/gui/cht_proposal.script"
local OURS = SELF .. "@getProposalStrings"
local VANILLA = "::/gui/construction/proposal_strings.script@getProposalStrings"
local HPS = "hummer_pier_spike::/gui/hps_proposal.script"
local RTR = "road_tunnel_ramp::/gui/rtr_proposal.script"
local NOVA = "nova_simple_elevated_rail_road_tools::/gui/construction/tools/pier_batch_proposal.script"
local REP = "Reputation: -3%"

-- As base's init.lua makes it in the GUI state (and logs it in a mod's
-- script state): any global assignment fails.
-- Its own _G, as in the game: the file makes the key data with rawset on
-- _G, and must not make it in the test's globals. data is unset there, not
-- the data() another file of the tests left in theirs.
local function strictEnv()
	local env = setmetatable({}, {
		__index = function(_, k) if k ~= "data" then return _G[k] end end,
		__newindex = function(_, k) error("global assignment: " .. tostring(k), 2) end,
	})
	rawset(env, "_G", env)
	return env
end
local H = dofile(root .. "/tests/engine_load.lua")
local function loadProposal()
	local chunk = assert(loadfile(PROPOSAL_FILE))
	setfenv(chunk, strictEnv())
	return chunk()
end

-- ug_require as the game has it: base's construction util, base's proposal
-- script and the other mods' proposal scripts given in mods.
local function stubRequire(cru, mods)
	_G.ug_require = function(name)
		if cru and name == "::/gui/construction/construction_react_util.tl" then return cru end
		if name == "::/gui/construction/proposal_strings.script.tl" then
			return { getProposalStrings = function() return { REP } end }
		end
		if mods and mods[name] then return mods[name] end
		error("module '" .. name .. "' not found")
	end
end

-- A fresh GUI install, loaded the way the UI loader loads it: in strict
-- mode only data() may be set, everything after runs where nothing may.
local function freshInstall(mods)
	package.loaded["hummer_construction_altitude_tooltip::/gui/cht_proposal.script.lua"] = nil
	local fresh = { getActionParams = function(action) return { constructionActionParams = action } end }
	stubRequire(fresh, mods)
	local c = assert(loadfile(root .. "/content/gui/cht.script.lua"))
	local env = setmetatable({}, { __index = _G, __newindex = function(t, k, v)
		if k ~= "data" then error("global assignment: " .. tostring(k), 2) end
		rawset(t, k, v)
	end })
	setfenv(c, env)
	c()
	env.data().prepare(nil)
	return fresh
end
local function scriptAction(script)
	return { getProposalStringsScript = script, constructionBuilder = {} }
end
-- what the engine calls for a ResName: the function of that name in a
-- fresh instance of the file
local function engineCall(res, ...)
	local fn = assert(res:match("@(%w+)$"), res)
	local ok, m = H.engineLoad(PROPOSAL_FILE)
	assert(ok, m)
	assert(type(m[fn]) == "function", "no " .. fn)
	return m[fn](...)
end

test("40444 port: no getProposalStringsScript, the Fn is wrapped, no script set", function()
	local before = #logs
	local fresh = freshInstall()
	local action = { constructionBuilder = {}, getProposalStringsFn = function() return { REP } end }
	fresh.getActionParams(action)
	local out = action.getProposalStringsFn(proposalAt(12))
	eq(#out, 2); eq(out[1], REP); eq(out[2], "標高: 12.0 m")
	eq(action.getProposalStringsScript, nil)
	eq(#logs, before)
end)

test("40444 port: a Script field that throws on read falls back to the Fn", function()
	local fresh = freshInstall()
	local action = setmetatable({ constructionBuilder = {}, getProposalStringsFn = function() return { REP } end }, {
		__index = function(_, k) if k == "getProposalStringsScript" then error("no such field") end end })
	fresh.getActionParams(action)
	eq(action.getProposalStringsFn(proposalAt(3))[2], "標高: 3.0 m")
end)

test("40456 port: our ResName replaces base's; the script gives base's line, then ours", function()
	local before = #logs
	local fresh = freshInstall()
	local action = scriptAction(VANILLA)
	fresh.getActionParams(action)
	eq(action.getProposalStringsScript, OURS)
	eq(action.getProposalStringsFn, nil, "no Fn added on 40456")
	local out = engineCall(OURS, proposalAt(38.864), {})
	eq(#out, 2); eq(out[1], REP); eq(out[2], "標高: 38.9 m")
	eq(#logs, before, "a working 40456 install and its lines log nothing")
end)

-- getModParams as the game has it in the GUI state; nil leaves it out
local function withParams(value, fn)
	local saved = _G.api.engine
	if value == "throws" then
		_G.api.engine = { config = { getModParams = function() error("no params here") end } }
	elseif value ~= nil then
		_G.api.engine = { config = { getModParams = function()
			return { hummer_construction_altitude_tooltip = { edge_line = value } }
		end } }
	end
	local ok, err = pcall(fn)
	_G.api.engine = saved
	if not ok then error(err, 0) end
end

test("40456 port: track and street tools get our ResName (setting on)", function()
	withParams(1, function()
		local before = #logs
		local fresh = freshInstall()
		for _, key in ipairs({ "trackEdgeBuilder", "streetEdgeBuilder" }) do
			local action = { getProposalStringsScript = VANILLA, [key] = {} }
			fresh.getActionParams(action)
			eq(action.getProposalStringsScript, OURS, key)
		end
		eq(#logs, before, "readable params log nothing")
	end)
end)

test("40456 port: setting 'hide' leaves track and street tools untouched, buildings not", function()
	withParams(2, function()
		local fresh = freshInstall()
		for _, key in ipairs({ "trackEdgeBuilder", "streetEdgeBuilder" }) do
			local action = { getProposalStringsScript = VANILLA, [key] = {} }
			fresh.getActionParams(action)
			eq(action.getProposalStringsScript, VANILLA, key)
		end
		local action = scriptAction(VANILLA)
		fresh.getActionParams(action)
		eq(action.getProposalStringsScript, OURS, "the building line stays")
	end)
end)

test("40444 port: setting 'hide' leaves the edge tools' Fn as it was", function()
	withParams(2, function()
		local fresh = freshInstall()
		local base = function() return { REP } end
		local action = { trackEdgeBuilder = {}, getProposalStringsFn = base }
		fresh.getActionParams(action)
		eq(action.getProposalStringsFn, base)
	end)
end)

test("40456 port: the setting is read again for each tool, not kept from an earlier game", function()
	local fresh
	withParams(1, function()
		fresh = freshInstall()
		local action = { getProposalStringsScript = VANILLA, trackEdgeBuilder = {} }
		fresh.getActionParams(action)
		eq(action.getProposalStringsScript, OURS)
	end)
	withParams(2, function()
		local action = { getProposalStringsScript = VANILLA, trackEdgeBuilder = {} }
		fresh.getActionParams(action)
		eq(action.getProposalStringsScript, VANILLA)
	end)
end)

test("40456 port: unreadable params keep the line on, logged once", function()
	withParams("throws", function()
		local before = #logs
		local fresh = freshInstall()
		for i = 1, 3 do
			local action = { getProposalStringsScript = VANILLA, trackEdgeBuilder = {} }
			fresh.getActionParams(action)
			eq(action.getProposalStringsScript, OURS)
		end
		eq(#logs, before + 1)
		assert(logs[#logs]:find("mod params unreadable", 1, true), logs[#logs])
	end)
end)

test("40456 port: other tools are left untouched", function()
	local fresh = freshInstall()
	local action = { getProposalStringsScript = VANILLA, bulldozer = {} }
	fresh.getActionParams(action)
	eq(action.getProposalStringsScript, VANILLA)
	-- a field that throws on read is not ours either
	local odd = setmetatable({ getProposalStringsScript = VANILLA }, { __index = function() error("no field") end })
	fresh.getActionParams(odd)
	eq(rawget(odd, "getProposalStringsScript"), VANILLA)
end)

test("40456 script: the dragged end without api.gui, the mouse failure logged once", function()
	local before = #logs
	local saved = _G.api.gui
	_G.api.gui = nil
	local ok, m = H.engineLoad(PROPOSAL_FILE)
	assert(ok, m)
	stubRequire()
	for i = 1, 3 do
		local out = m.getProposalStrings(dragged())
		eq(#out, 2); eq(out[1], REP); eq(out[2], "標高: 20.0 m")
	end
	_G.api.gui = saved
	eq(#logs, before + 1, "one line for the mouse")
	assert(logs[#logs]:find("api.gui.mouse unavailable", 1, true), logs[#logs])
	-- the building line does not touch the mouse: no log
	local m2 = select(2, H.engineLoad(PROPOSAL_FILE))
	eq(m2.getProposalStrings(proposalAt(5), {})[2], "標高: 5.0 m")
	eq(#logs, before + 1)
end)

test("40456 script: 'hide' read in the script state drops the edge line, keeps the building line", function()
	withParams(2, function()
		local ok, m = H.engineLoad(PROPOSAL_FILE)
		assert(ok, m)
		stubRequire()
		local out = m.getProposalStrings(dragged())
		eq(#out, 1); eq(out[1], REP)
		-- hidden: the segments are not even read
		local guarded = setmetatable({}, { __index = function(_, k)
			if k == "proposal" then error("segments read while hidden") end
		end })
		eq(#m.getProposalStrings(guarded, {}), 1)
		eq(m.getProposalStrings(proposalAt(6), {})[2], "標高: 6.0 m")
	end)
end)

test("40456 script: edge line after another mod of FAMILY keeps both lines", function()
	local ok, m = H.engineLoad(PROPOSAL_FILE)
	assert(ok, m)
	stubRequire(nil, { [RTR .. ".lua"] = { getProposalStrings = function() return { REP, "rtr" } end } })
	local out = m.getProposalStringsAfterRtr(dragged())
	eq(#out, 3); eq(out[2], "rtr"); eq(out[3], "標高: 20.0 m")
end)

-- The HPS e2e of 2026-12-04 logged ERRORs for globals set while the GUI
-- loaded a mod's file; the engine's state logs them too.
test("regression: no global is assigned loading the script, installing or drawing", function()
	local m = loadProposal()
	stubRequire()
	eq(#m.getProposalStrings(proposalAt(5), {}), 2)
	local fresh = freshInstall()
	local action = scriptAction(VANILLA)
	fresh.getActionParams(action)
	fresh.getActionParams(action)
	eq(action.getProposalStringsScript, OURS)
	-- the file itself: data() for the engine, the table returned for ug_require
	local src = H.readFile(PROPOSAL_FILE)
	assert(src:find("\nfunction data%(%)\n\treturn M\nend\n"), "data() gives the table")
	assert(not src:find("require", 1, true) or not src:find("[^_]require%s*\""), "the script file requires nothing of ours")
	assert(src:find("\nreturn M\n*$"), "the file returns its table")
end)

-- The e2e of 2026-12-04 on 40456: "function data() not defined" for each
-- mod's script, as the file only returned its table.
test("40456 engine load: data() gives the table with base's name and the chains, no global made", function()
	-- data unset, and data = false as base's init.lua leaves it
	for _, preset in ipairs({ { data = nil }, { data = false } }) do
		local ok, t, env, ret = H.engineLoad(PROPOSAL_FILE, preset)
		assert(ok, t)
		eq(type(t.getProposalStrings), "function")
		eq(type(t.getProposalStringsAfterHpsRtrNova), "function")
		eq(type(t.scriptFor), "function")
		eq(ret, t, "the chunk returns the same table")
	end
end)

test("regression: the file that only returned its table is refused as the engine refused it", function()
	local ok, err = H.engineLoadSource(H.withoutData(H.readFile(PROPOSAL_FILE)), "before")
	eq(ok, false)
	eq(err, "function data() not defined")
end)

test("regression: data() set by plain assignment where data is unset makes a global", function()
	-- init.lua sets data = false first, so in the game this is the spare
	-- path: it guards a state where data has been cleared
	local src = H.readFile(PROPOSAL_FILE)
	local plain, n = src:gsub("\nif data == nil and type%(rawset%)[^\n]*\n", "\n")
	eq(n, 1, "the rawset line")
	local ok, err = H.engineLoadSource(plain, "plain")
	eq(ok, false)
	assert(tostring(err):find("data", 1, true), err)
end)

test("40456 chain: loading the mod before us leaves the data() there was before", function()
	local envRef
	local ok, m, env = H.engineLoad(PROPOSAL_FILE, { globals = { ug_require = function(name)
		-- the other mod's file sets its own data(), as ours does
		rawset(envRef, "data", function() return "theirs" end)
		if name == HPS .. ".lua" then return { getProposalStrings = function() return { REP } end } end
		error("module '" .. name .. "' not found")
	end } })
	assert(ok, m)
	envRef = env
	local own = rawget(env, "data")
	local out = m.getProposalStringsAfterHps(proposalAt(5), {})
	eq(out[1], REP)
	eq(rawget(env, "data"), own, "data() put back")
end)

test("40456 GUI: cht.script loads the script, then its own data() is the one left, no global made", function()
	local env, created = H.env()
	local mine
	rawset(env, "require", function(name)
		eq(name, "hummer_construction_altitude_tooltip::/gui/cht_proposal.script.lua")
		local c = assert(loadfile(PROPOSAL_FILE))
		setfenv(c, env)
		mine = c()
		return mine
	end)
	local c = assert(loadfile(root .. "/content/gui/cht.script.lua"))
	setfenv(c, env)
	local gui = c()
	eq(#created, 0, "created: " .. table.concat(created, ", "))
	local fromData = rawget(env, "data")()
	assert(fromData ~= mine and type(fromData.prepare) == "function", "the react loader gets cht.script's table")
	if gui ~= nil then eq(fromData, gui) end
end)

test("40456 family: the four mods load the engine's way and chain in every order", function()
	local here, missing = H.checkFamily(root, "Cht")
	if #missing > 0 then print("     (skipped: " .. table.concat(missing, ", ") .. " not checked out next to this mod)") end
	assert(#here >= 1)
end)

test("40456 chain: after other mods of the family, their lines first, then ours", function()
	local mods = {
		[HPS .. ".lua"] = { getProposalStrings = function() return { REP, "Deck altitude: 17.0 m" } end },
		[RTR .. ".lua"] = { getProposalStringsAfterHps = function() return { REP, "Deck altitude: 17.0 m", "Grade 4%" } end },
	}
	local fresh = freshInstall(mods)
	local a1 = scriptAction(HPS .. "@getProposalStrings")
	local a2 = scriptAction(RTR .. "@getProposalStringsAfterHps")
	fresh.getActionParams(a1)
	fresh.getActionParams(a2)
	eq(a1.getProposalStringsScript, SELF .. "@getProposalStringsAfterHps")
	eq(a2.getProposalStringsScript, SELF .. "@getProposalStringsAfterHpsRtr")
	local out = engineCall(a2.getProposalStringsScript, proposalAt(5), {})
	eq(#out, 4); eq(out[1], REP); eq(out[2], "Deck altitude: 17.0 m"); eq(out[3], "Grade 4%"); eq(out[4], "標高: 5.0 m")
	out = engineCall(a1.getProposalStringsScript, proposalAt(5), {})
	eq(#out, 3); eq(out[3], "標高: 5.0 m")
end)

test("40456 chain: a mod after us calls our function for the chain before us", function()
	local m = loadProposal()
	stubRequire(nil, { [RTR .. ".lua"] = { getProposalStrings = function() return { REP, "Grade 4%" } end } })
	-- what HPS's block does after "…cht_proposal.script@getProposalStringsAfterRtr"
	local out = m.getProposalStringsAfterRtr(proposalAt(5), {})
	eq(#out, 3); eq(out[2], "Grade 4%"); eq(out[3], "標高: 5.0 m")
end)

test("40456 chain names: every chain of the other three, none with us, none twice", function()
	local m = loadProposal()
	local n = 0
	for k, v in pairs(m) do
		if type(v) == "function" and k:find("^getProposalStrings") then
			n = n + 1
			assert(not k:find("Cht", 1, true), k)
		end
	end
	eq(n, 16) -- 1 + 3 + 3*2 + 3*2*1
	for _, k in ipairs({ "getProposalStrings", "getProposalStringsAfterHps", "getProposalStringsAfterNovaRtrHps",
		"getProposalStringsAfterRtrNova" }) do
		eq(type(m[k]), "function", k)
	end
	eq(m.getProposalStringsAfterHpsHps, nil)
end)

test("40456 family: the four mods and their files, as every mod of the family lists them", function()
	local c = loadProposal().chain
	local want = { Hps = HPS, Cht = SELF, Rtr = RTR, Nova = NOVA }
	local n = 0
	for k, v in pairs(c.FAMILY) do n = n + 1; eq(v, want[k], k) end
	eq(n, 4)
	eq(c.SELF, "Cht")
	eq(c.BASE .. "@" .. c.FN, VANILLA)
	-- our entry names this file
	eq(root .. "/content/" .. SELF:match("::/(.*)$") .. ".lua", PROPOSAL_FILE)
end)

test("40456 names: unknown, odd and repeated names are left in place", function()
	local S = loadProposal().scriptFor
	for _, prev in ipairs({ "other_mod::/gui/x.script@getProposalStrings", "::/gui/construction/proposal_strings.script@other",
		HPS .. "@getProposalStringsAfterXyz", HPS .. "@getProposalStringsAfterRtrRtr", HPS .. "@getProposalStringsAfterHps",
		HPS .. "@getProposalStringsAfterrtr", HPS .. "@somethingElse", "", "no at sign", 12 }) do
		eq(S(prev), nil, tostring(prev))
	end
	eq(S(nil), nil)
	-- a chain that holds us already is given back as it is
	local ours = SELF .. "@getProposalStringsAfterHps"
	eq(S(ours), ours)
	eq(S(RTR .. "@getProposalStringsAfterCht"), RTR .. "@getProposalStringsAfterCht")
	eq(S(VANILLA), OURS)
	eq(S(NOVA .. "@getProposalStringsAfterRtr"), SELF .. "@getProposalStringsAfterRtrNova")
end)

test("40456 unknown previous script: left in place, said once", function()
	local before = #logs
	local fresh = freshInstall()
	local other = "other_mod::/gui/x.script@getProposalStrings"
	local a, b = scriptAction(other), scriptAction(other)
	fresh.getActionParams(a)
	fresh.getActionParams(b)
	eq(a.getProposalStringsScript, other)
	eq(b.getProposalStringsScript, other)
	eq(#logs, before + 1)
	assert(logs[#logs]:find("[CHT] script other_mod::/gui/x.script@getProposalStrings is not one we can chain after", 1, true), logs[#logs])
end)

test("40456 twice: the same action again and a second prepare do not stack", function()
	local fresh = freshInstall()
	local action = scriptAction(VANILLA)
	fresh.getActionParams(action)
	fresh.getActionParams(action)
	local again = scriptAction(OURS)
	fresh.getActionParams(again)
	eq(again.getProposalStringsScript, OURS)
	eq(action.getProposalStringsScript, OURS)
	eq(#engineCall(OURS, proposalAt(5), {}), 2)
end)

test("40456 setting the script throws: the tool still opens, said once", function()
	local before = #logs
	local fresh = freshInstall()
	local action = setmetatable({}, {
		__index = function(_, k)
			if k == "getProposalStringsScript" then return VANILLA end
			if k == "constructionBuilder" then return {} end
		end,
		__newindex = function() error("read-only") end })
	fresh.getActionParams(action)
	fresh.getActionParams(setmetatable({}, getmetatable(action)))
	eq(#logs, before + 1)
	assert(logs[#logs]:find("setting the script failed", 1, true), logs[#logs])
end)

test("40456 failures: a previous script that throws, returns no table or does not load; a line that throws", function()
	local before = #logs
	local m = loadProposal()
	stubRequire(nil, { [RTR .. ".lua"] = { getProposalStringsAfterHps = function() error("boom") end } })
	local out = m.getProposalStringsAfterHpsRtr(proposalAt(5), {})
	eq(#out, 2); eq(out[1], REP); eq(out[2], "標高: 5.0 m")
	eq(#m.getProposalStringsAfterHpsRtr(proposalAt(5), {}), 2)
	eq(#logs, before + 1, "said once")
	assert(logs[#logs]:find("previous lines failed", 1, true), logs[#logs])
	local m2 = loadProposal()
	stubRequire(nil, { [RTR .. ".lua"] = { getProposalStringsAfterHps = function() return "x" end } })
	eq(#m2.getProposalStringsAfterHpsRtr(proposalAt(5), {}), 2)
	local m3 = loadProposal()
	stubRequire()
	local loads = 0
	local saved = _G.ug_require
	_G.ug_require = function(n) if n == RTR .. ".lua" then loads = loads + 1 end return saved(n) end
	eq(#m3.getProposalStringsAfterHpsRtr(proposalAt(5), {}), 2)
	eq(#m3.getProposalStringsAfterHpsRtr(proposalAt(5), {}), 2)
	eq(loads, 1, "a failed load is cached")
	local said = 0
	for i = before + 1, #logs do
		if logs[i]:find("cannot load " .. RTR .. ".lua", 1, true) then said = said + 1 end
	end
	eq(said, 1)
	-- a proposal that throws on every read: base's lines are kept
	local m4 = loadProposal()
	stubRequire()
	local bad = setmetatable({}, { __index = function() error("engine says no") end })
	out = m4.getProposalStrings(bad, {})
	eq(#out, 1); eq(out[1], REP)
	eq(#m4.getProposalStrings(nil, nil), 1)
end)

test("40456 odd proposals: empty, userdata, cyclic, toAdd only: no error", function()
	local m = loadProposal()
	stubRequire()
	eq(#m.getProposalStrings({ toAdd = {} }, {}), 1)
	local ud = newproxy and newproxy(false) or io.stdout
	eq(#m.getProposalStrings({ toAdd = { ud } }, {}), 1)
	eq(#m.getProposalStrings(ud, {}), 1)
	local cyc = { transf = transfAt(4) }; cyc.self = cyc
	local out = m.getProposalStrings({ toAdd = { cyc } }, {})
	eq(#out, 2); eq(out[2], "標高: 4.0 m")
end)

test("40456 no output: neither debugPrint nor print, the lines are still made", function()
	local m = loadProposal()
	stubRequire()
	local savedD, savedP = debugPrint, print
	debugPrint = nil; print = nil
	local ok, out = pcall(m.getProposalStringsAfterRtr, proposalAt(5), {})
	debugPrint = savedD; print = savedP
	assert(ok, tostring(out))
	eq(#out, 2); eq(out[1], REP); eq(out[2], "標高: 5.0 m")
end)

test("res file points at the install script", function()
	dofile(root .. "/content/gui/cht.res.lua")
	local d = data()
	eq(d.type, "react-replacement-config")
	eq(d.data.filePath, "hummer_construction_altitude_tooltip::/gui/cht.script")
	eq(d.data.doReplaceFn, "prepare")
	-- the script must export that function
	local c = assert(loadfile(root .. "/content/gui/cht.script.lua"))
	c()
	eq(type(data().prepare), "function")
end)

-- a small JSON decoder (objects, arrays, strings with escapes, numbers,
-- true/false/null): enough for strings.json and _metadata/modinfo.json,
-- whose keys contain spaces and escaped quotes
local function decodeJson(src)
	local pos = 1
	local function ws() pos = src:find("[^ \t\r\n]", pos) or #src + 1 end
	local value
	local function str()
		local out, i = {}, pos + 1
		while true do
			local c = src:sub(i, i)
			assert(c ~= "", "unterminated string")
			if c == '"' then pos = i + 1; return table.concat(out) end
			assert(c:byte() >= 0x20, "control character in string")
		if c == "\\" then
				local e = src:sub(i + 1, i + 1)
				local map = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
				if e == "u" then
					local cp = tonumber(src:sub(i + 2, i + 5), 16)
					assert(cp and cp < 0x80, "only ASCII \\u escapes are expected")
					out[#out + 1] = string.char(cp); i = i + 6
				else
					out[#out + 1] = assert(map[e], "bad escape"); i = i + 2
				end
			else
				out[#out + 1] = c; i = i + 1
			end
		end
	end
	function value()
		ws()
		local c = src:sub(pos, pos)
		if c == "{" then
			local t = {}
			pos = pos + 1; ws()
			if src:sub(pos, pos) == "}" then pos = pos + 1; return t end
			while true do
				ws(); assert(src:sub(pos, pos) == '"', "key expected at " .. pos)
				local k = str(); ws()
				assert(src:sub(pos, pos) == ":", ": expected at " .. pos); pos = pos + 1
				assert(t[k] == nil, "duplicate key " .. k)
				t[k] = value(); ws()
				local d = src:sub(pos, pos); pos = pos + 1
				if d == "}" then return t end
				assert(d == ",", ", or } expected at " .. pos)
			end
		elseif c == "[" then
			local t = {}
			pos = pos + 1; ws()
			if src:sub(pos, pos) == "]" then pos = pos + 1; return t end
			while true do
				t[#t + 1] = value(); ws()
				local d = src:sub(pos, pos); pos = pos + 1
				if d == "]" then return t end
				assert(d == ",", ", or ] expected at " .. pos)
			end
		elseif c == '"' then
			return str()
		end
		for lit, v in pairs({ ["true"] = true, ["false"] = false, ["null"] = false }) do
			if src:sub(pos, pos + #lit - 1) == lit then pos = pos + #lit; return v end
		end
		local num = src:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
		local n = num and tonumber(num)
		assert(n, "bad value at " .. pos)
		pos = pos + #num
		return n
	end
	local v = value(); ws()
	assert(pos > #src, "trailing data at " .. pos)
	return v
end

local function readJson(rel)
	local f = assert(io.open(root .. "/" .. rel))
	local src = f:read("*a")
	f:close()
	return decodeJson(src)
end

local GAME_LANGS = { "en", "ja", "de", "es", "fr", "it", "ko", "nl", "pl", "pt_BR", "ru", "zh_CN", "zh_TW" }

test("decodeJson: escapes, nesting, rejects broken input", function()
	local v = decodeJson('{"a \\"b\\"": ["x", 1, true], "c": {"d": "\\u0041\\n"}}')
	eq(v['a "b"'][1], "x"); eq(v['a "b"'][2], 1); eq(v['a "b"'][3], true)
	eq(v.c.d, "A\n")
	eq((pcall(decodeJson, '{"a": "b"')), false)
	eq((pcall(decodeJson, '{"a": "b",}')), false)
	eq((pcall(decodeJson, '{"a": 1, "a": 2}')), false)
	eq((pcall(decodeJson, '[1-]')), false)
	eq((pcall(decodeJson, '["a\\nb"]')), true) -- an escaped newline is fine
	eq((pcall(decodeJson, '["a' .. "\n" .. 'b"]')), false) -- a raw one is not
end)

test("_metadata/modinfo.json: readable name, summary, author, tag", function()
	local info = readJson("_metadata/modinfo.json")
	local keys = {}
	for k in pairs(info) do keys[#keys + 1] = k end
	table.sort(keys)
	eq(table.concat(keys, ","), "authors,description,name,summary,tags,url")
	-- English only (user, 2026-11-22): the mod list and mod.io show one name
	-- for every language; Japanese stays in the summary and description
	eq(info.name, "Construction Altitude Tooltip")
	assert(not info.name:find("[\128-\255]"), "name must be plain ASCII")
	assert(info.summary:find(" / ", 1, true) and info.summary:find("[\128-\255]"), "summary keeps the Japanese half")
	-- mod.io limits, counted in characters (UTF-8 lead bytes)
	local function chars(str) return select(2, str:gsub("[^\128-\191]", "")) end
	assert(chars(info.name) <= 50, "name too long for mod.io")
	assert(chars(info.summary) <= 250, "summary too long for mod.io")
	assert(chars(info.description) <= 50000, "description too long for mod.io")
	eq(info.authors[1].name, "hummer")
	eq(info.authors[1].role, "CREATOR")
	eq(info.tags[1], "Script Mod")
	eq(info.url, "https://github.com/hummer98/tpf3-construction-altitude-tooltip")
end)

local function sections(text)
	local paras, from = {}, 1
	while true do
		local at = text:find("\n\n", from, true)
		paras[#paras + 1] = text:sub(from, (at or 0) - 1)
		if not at then break end
		from = at + 2
	end
	local found = {}
	for _, para in ipairs(paras) do
		local head = para:match("^%[([^%]\n]+)%] ")
		assert(head, "paragraph without a language heading: " .. para:sub(1, 30))
		found[#found + 1] = { head = head, text = para }
	end
	return found
end

-- each language names the slider as the game does (base.mo "Height"), or
-- players can't find it
test("modinfo description: every language, each naming the official slider", function()
	local info = readJson("_metadata/modinfo.json")
	local official = {
		en = { "English", "Height" }, ja = { "日本語", "高度" },
		de = { "Deutsch", "Höhe" }, es = { "Español", "Altura" },
		fr = { "Français", "Hauteur" }, it = { "Italiano", "Altezza" },
		ko = { "한국어", "높이" }, nl = { "Nederlands", "Hoogte" },
		pl = { "Polski", "Wysokość" }, pt_BR = { "Português (Brasil)", "Altura" },
		ru = { "Русский", "Высота" }, zh_CN = { "简体中文", "高度" },
		zh_TW = { "繁體中文", "高度" },
	}
	local found = sections(info.description)
	eq(#found, #GAME_LANGS, "one section per game language")
	for i, lang in ipairs(GAME_LANGS) do
		eq(found[i].head, official[lang][1], "section " .. i)
		assert(found[i].text:find(official[lang][2], 1, true), lang .. " doesn't name " .. official[lang][2])
	end
	assert(found[1].text:find("License: MIT", 1, true)
		and found[1].text:find("github.com/hummer98/tpf3-construction-altitude-tooltip", 1, true), "licence and source link")
end)

-- the mod.io web page text is kept in docs/ (the uploader has no field for
-- it); it must say the same as the in-game description
test("docs/modio_description.md matches modinfo.json", function()
	local info = readJson("_metadata/modinfo.json")
	local f = assert(io.open(root .. "/docs/modio_description.md"))
	local md = f:read("*a")
	f:close()
	assert(md:find(info.summary, 1, true), "summary differs")
	for _, s in ipairs(sections(info.description)) do
		local head, title, body = s.text:match("^%[([^%]]+)%] ([^\n]+)\n(.*)$")
		assert(md:find("## " .. head .. ": " .. title .. "\n\n" .. body .. "\n", 1, true), head .. " section differs")
	end
end)

-- the line's label and the mod setting's texts, nothing else
local STRING_KEYS = { cht_altitude = true, cht_edge_line_name = true, cht_edge_line_tip = true,
	cht_edge_line_show = true, cht_edge_line_hide = true }

test("mod.json: the road/track setting, shown by default, its texts in strings.json", function()
	local mod = readJson("mod.json")
	eq(type(mod.params), "table")
	eq(#mod.params, 1)
	local p = mod.params[1]
	eq(p.key, core.EDGE_PARAM)
	eq(p.uiType, "ComboBox")
	eq(p.defaultIndex, 0, "index 0 = the first value = shown")
	eq(#p.values, 2)
	-- the game hands the value as a 1-based index into values
	eq(p.values[core.EDGE_SHOW], "cht_edge_line_show")
	eq(p.values[core.EDGE_HIDE], "cht_edge_line_hide")
	for _, k in ipairs({ p.name, p.tooltip, p.values[1], p.values[2] }) do
		assert(STRING_KEYS[k], "not a strings.json key: " .. tostring(k))
	end
end)

test("strings.json: the label and the setting in every game language, nothing else", function()
	local langs = readJson("strings.json")
	local known = {}
	for _, lang in ipairs(GAME_LANGS) do
		known[lang] = true
		local t = assert(langs[lang], "missing language " .. lang)
		for k in pairs(STRING_KEYS) do
			assert(type(t[k]) == "string" and t[k] ~= "", lang .. " lacks " .. k)
		end
		for k in pairs(t) do assert(STRING_KEYS[k], lang .. " unused key " .. k) end
	end
	for lang in pairs(langs) do assert(known[lang], "unknown language " .. lang) end
end)

-- the game resolves "<modId>::/..." by mod.json's modId and loads the mod
-- from "<modId>_<major>", so a rename must change all of them
test("modId, folder name and every require prefix agree", function()
	local f = assert(io.open(root .. "/mod.json"))
	local modId = f:read("*a"):match('"modId"%s*:%s*"([^"]+)"')
	f:close()
	eq(modId, "hummer_construction_altitude_tooltip")
	local folder = (root == "." and io.popen("pwd"):read("*l") or root):match("([^/]+)/?$")
	if folder:match("_%d+$") then eq((folder:gsub("_%d+$", "")), modId, "folder name") end
	for _, name in ipairs({ "cht.res.lua", "cht.script.lua" }) do
		local h = assert(io.open(root .. "/content/gui/" .. name))
		local src = h:read("*a")
		h:close()
		for prefix in src:gmatch('"([%w_]+)::/') do eq(prefix, modId, name) end
	end
	-- the 40456 chain names the other mods' files too: only ours is checked
	local chain = core.chain
	eq(chain.FAMILY[chain.SELF]:match("^([%w_]+)::/"), modId, "cht_proposal.script.lua")
end)

-- the README is the GitHub landing page; both languages must point at the
-- published mod.io page, not the pre-release placeholder
test("README links the mod.io page in both languages", function()
	local f = assert(io.open(root .. "/README.md"))
	local src = f:read("*a")
	f:close()
	local url = "https://mod.io/g/transportfever3/m/construction-altitude-tooltip"
	local split = assert(src:find("\n## 日本語", 1, true), "Japanese section")
	assert(src:sub(1, split):find(url, 1, true), "English section link")
	assert(src:sub(split):find(url, 1, true), "Japanese section link")
	assert(not src:find("link follows after", 1, true), "English placeholder left")
	assert(not src:find("リンクを載せます", 1, true), "Japanese placeholder left")
end)

print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
