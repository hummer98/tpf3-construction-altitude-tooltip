-- The altitude line itself, and the 40456 tooltip port: build 40456 names a
-- script in the action (getProposalStringsScript, "file.script@fn") that the
-- engine calls with only (proposal, proposalData), in a Lua state of its own
-- (HPS e2e 2026-12-04: nothing the GUI set was seen there), and reads its
-- global data(), as for every .script.lua. base's init.lua treats a global
-- assignment as an error, so data() is the only global, set without tripping
-- that check (the end of this file); the table is returned too. It
-- ug_requires only the script before it in the chain (base's .tl or a mod of
-- FAMILY): whether a mod's file loads in that state is untried, so a failed
-- load falls back to base's lines. cht.script.lua (the GUI side) loads it for the same line
-- on 40444 and for the name to put in the action. No engine access outside
-- pcall, testable offline.
local M = {}

-- Logs only failures, once each: the line runs on every cursor move. No
-- output at all (neither debugPrint nor print in this state) must not break
-- the tooltip; msg may be a function, so a line already out costs nothing.
local reported = {}
local function report(key, msg)
	if reported[key] then return end
	reported[key] = true
	local out = debugPrint or print
	if type(out) ~= "function" then return end
	local ok, text = pcall(function() return type(msg) == "function" and msg() or msg end)
	if not ok then text = key .. " (message failed: " .. tostring(text) .. ")" end
	pcall(out, "[CHT] " .. tostring(text))
end
M.report = report

local function isNumber(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- Altitude of the placement point: the first construction's origin z. For a
-- template this is the first construction in the proposal (not verified to
-- be the one under the cursor); one number keeps the line short. World z is
-- what the game itself shows as altitude (TerrainTooltip "Height" mode
-- prints mouse terrain pos.z).
--   origins : list of origin z values (false for unknown entries)
function M.placementAltitude(origins)
	for i = 1, #(origins or {}) do
		if isNumber(origins[i]) then return origins[i] end
	end
	return nil
end

-- Use the game's own altitude formatter when it works, so units and number
-- style match the terrain tooltip; fall back to plain metres.
function M.formatAltitude(label, z, formatFn)
	if math.abs(z) < 0.05 then z = 0 end -- avoid "-0.0 m"
	if type(formatFn) == "function" then
		local ok, s = pcall(formatFn, z, 1)
		if ok and type(s) == "string" and s ~= "" then
			return string.format("%s: %s", label, s)
		end
	end
	return string.format("%s: %.1f m", label, z)
end

-- Resolve a strings.json key with the game's _(), falling back when the
-- key is missing (then _() echoes the key back) or _ is unavailable.
function M.label(translate, key, fallback)
	if type(translate) ~= "function" then return fallback end
	local ok, v = pcall(translate, key)
	if not ok or type(v) ~= "string" or v == "" or v == key then return fallback end
	return v
end

-- Copy the strings another layer produced so we never mutate a list the
-- caller (base reputation line, other mods) might keep.
function M.appendLine(base, line)
	local out = {}
	for i = 1, #(base or {}) do out[i] = base[i] end
	if line then out[#out + 1] = line end
	return out
end

local function originZ(transf)
	if transf == nil then return nil end
	-- Mat4f is column-major with 1-based __index; 15 = translation z. Read it
	-- directly: this runs on every cursor move and needs no API allocation.
	local ok, z = pcall(function() return transf[15] end)
	if ok and type(z) == "number" then return z end
	ok, z = pcall(function()
		return transf:transformPosition(api.type.Vec3f.new(0, 0, 0)).z
	end)
	if ok and type(z) == "number" then return z end
	return nil
end

-- Origin z of the construction to add. It already includes the toolbar
-- "Height" slider (in game the origin moved 3 m per 3 m slider step), so
-- the shown altitude follows raising and lowering without extra work.
-- proposal.toAdd converts every construction (subconstructions included)
-- to Lua on each cursor move (17-18 ms seen for large ones); base reads
-- toAdd_native:at(1).transf (industry_util.tl), so try that first and only
-- fall back to the converted list if it fails.
local function readOrigins(proposal)
	if proposal == nil then return {} end
	-- size() first: a road or track proposal has none, and at(1) on an
	-- empty native vector is not something to try every frame.
	local ok, transf = pcall(function()
		local v = proposal.toAdd_native
		if v:size() < 1 then return nil end
		return v:at(1).transf
	end)
	local z = ok and originZ(transf) or nil
	if z then return { z } end
	local origins = {}
	local toAdd = proposal.toAdd or {}
	for i = 1, #toAdd do
		local entry = toAdd[i]
		origins[i] = entry and originZ(entry.transf) or false
		if origins[i] then break end -- only the first known origin is shown
	end
	return origins
end

-- Looked up under pcall: in an API-restricted context touching api.util
-- may throw, and the plain-metres fallback should still be shown.
local function altitudeFormatter()
	local ok, fn = pcall(function() return api.util.formatAltitude end)
	if ok and type(fn) == "function" then return fn end
	return nil
end

-- The building line: nil when the proposal adds no construction.
function M.constructionLine(proposal)
	local z = M.placementAltitude(readOrigins(proposal))
	if not z then return nil end
	return M.formatAltitude(M.label(_, "cht_altitude", "Altitude"), z, altitudeFormatter())
end

-- Road / track line ----------------------------------------------------------
-- While a road or a track is dragged (streetEdgeBuilder / trackEdgeBuilder),
-- the line gives the altitude of the end being dragged. The player can hide
-- it in the mod settings (mod.json "edge_line"), as Track & Road Build Info
-- shows a height line of its own for the same tools.
M.MOD_ID = "hummer_construction_altitude_tooltip"
M.EDGE_PARAM = "edge_line"
-- the game hands a param as the 1-based index into its mod.json values
M.EDGE_SHOW = 1
M.EDGE_HIDE = 2

-- Whether the road/track line is wanted, from getModParams()'s result.
-- Anything but a readable "hide" (no params, mod missing, a value from a
-- future mod.json) keeps the default, shown.
-- Indexed under pcall: the result may be a table or a userdata (Track & Road
-- Build Info accepts both).
local function at(t, k)
	if t == nil then return nil end
	local ok, v = pcall(function() return t[k] end)
	return ok and v or nil
end
function M.edgeLineWanted(all)
	return tonumber(at(at(all, M.MOD_ID), M.EDGE_PARAM)) ~= M.EDGE_HIDE
end

-- true, params / false, error. GUI scripts read them; the react recipe state
-- gave nil (tf3_kb script.md); the proposal script state is untried.
function M.readModParams()
	return pcall(function() return api.engine.config.getModParams() end)
end

local function vec3(v)
	if v == nil then return nil end
	local ok, x, y, z = pcall(function() return v.x, v.y, v.z end)
	if ok and isNumber(x) and isNumber(y) and isNumber(z) then return { x = x, y = y, z = z } end
	return nil
end

-- A native vector (size / 1-based at) first, as base reads toAdd_native,
-- then the converted list; {} when neither reads.
local function listOf(owner, key)
	local ok, list = pcall(function()
		local v = owner[key .. "_native"]
		local out = {}
		for i = 1, v:size() do out[i] = v:at(i) end
		return out
	end)
	if ok then return list end
	ok, list = pcall(function() return owner[key] end)
	return ok and type(list) == "table" and list or {}
end

-- The added segments of a proposal as plain tables:
--   segs  : { { n0 = id, n1 = id, p0 = {x,y,z} or nil, p1 = ... } }
--   added : { [node id] = {x,y,z} } for the added nodes
local function readEdges(proposal)
	local segs, added = {}, {}
	if proposal == nil then return segs, added end
	local ok, street = pcall(function() return proposal.proposal end)
	if not ok or street == nil then return segs, added end
	for _, n in ipairs(listOf(street, "addedNodes")) do
		local okN, id, pos = pcall(function() return n.entity, n.comp.position end)
		if okN and id ~= nil then added[id] = vec3(pos) or added[id] or false end
	end
	for _, s in ipairs(listOf(street, "addedSegments")) do
		local okS, n0, n1, p0, p1 = pcall(function()
			local c = s.comp
			return c.node0, c.node1, c.position0, c.position1
		end)
		if okS then segs[#segs + 1] = { n0 = n0, n1 = n1, p0 = vec3(p0), p1 = vec3(p1) } end
	end
	return segs, added
end
M.readEdges = readEdges

-- The end of the added segments being dragged, as {x,y,z}; nil when there is
-- none. The ends are the nodes only one added segment touches (all ends when
-- none is, as for a closed loop). With the mouse (x, y), the end nearest to
-- it, of the ends and of the nodes three or more segments meet at (an end
-- snapped onto the middle of a road splits it there; a node two segments
-- share is one a long drag passes through); without, an added node before an existing one (a drag starting on a
-- road keeps that road's node), and of those the last segment's end side:
-- the order of the segments is untried, so that part is a guess.
function M.edgeEnd(segs, added, mouse)
	added = added or {}
	local degree, ends = {}, {}
	for _, s in ipairs(segs or {}) do
		for side = 0, 1 do
			local id = s["n" .. side]
			local key = id ~= nil and id or {}
			degree[key] = (degree[key] or 0) + 1
			ends[#ends + 1] = { key = key, id = id, pos = s["p" .. side] or (id ~= nil and added[id] or nil) or nil }
		end
	end
	local cands, seen = {}, {}
	local function collect(only1)
		for _, e in ipairs(ends) do
			if e.pos and not seen[e.key] and (not only1 or degree[e.key] == 1) then
				seen[e.key] = true
				cands[#cands + 1] = e
			end
		end
	end
	collect(true)
	if #cands == 0 then collect(false) end
	if #cands == 0 then return nil end
	if mouse and isNumber(mouse.x) and isNumber(mouse.y) then
		local best, bestD
		for _, e in ipairs(ends) do
			if e.pos and degree[e.key] ~= 2 then
			local dx, dy = e.pos.x - mouse.x, e.pos.y - mouse.y
			local d = dx * dx + dy * dy
			if not bestD or d < bestD then best, bestD = e, d end
			end
		end
		return best.pos
	end
	local pick
	for _, e in ipairs(cands) do
		if e.id ~= nil and added[e.id] ~= nil then pick = e end
	end
	return (pick or cands[#cands]).pos
end

-- The mouse on the terrain, as {x, y}; or nil and why. api.gui is there in
-- the GUI state (40444's Fn); in the 40456 proposal script state it is
-- expected to be missing (tf3_kb construction.md), and then the ends alone
-- decide.
function M.mousePosition()
	local okG, mouse = pcall(function() return api.gui.mouse end)
	if not okG or mouse == nil then return nil, "nogui", "api.gui.mouse unavailable: " .. tostring(mouse) end
	local ok, has, pos = pcall(function()
		if not mouse.hasTerrainPosition() then return false end
		return true, mouse.getTerrainPosition()
	end)
	if not ok then return nil, "error", "mouse read failed: " .. tostring(has) end
	if not has then return nil, "offterrain", "mouse not over the terrain" end
	local p = vec3(pos)
	if not p then
		local okXY, x, y = pcall(function() return pos.x, pos.y end)
		if okXY and isNumber(x) and isNumber(y) then return { x = x, y = y } end
		return nil, "badpos", "mouse position is not a vector: " .. tostring(pos)
	end
	return p
end

local edgeWanted -- nil until read
function M.edgeLine(proposal)
	-- Params are fixed for a loaded game: read once, not on every cursor
	-- move. Before the segments, so a hidden line costs no copying.
	if edgeWanted == nil then
		local okP, all = M.readModParams()
		edgeWanted = not okP or M.edgeLineWanted(all)
	end
	if not edgeWanted then return nil end
	local segs, added = readEdges(proposal)
	if #segs == 0 then return nil end
	local mouse, why, msg = M.mousePosition()
	if not mouse then
		report("mouse:" .. why, function() return "edge line: " .. msg .. "; using the segment ends alone" end)
	end
	local p = M.edgeEnd(segs, added, mouse)
	if not p then return nil end
	return M.formatAltitude(M.label(_, "cht_altitude", "Altitude"), p.z, altitudeFormatter())
end

-- The line every tool gets: the building's, or else the dragged end's. A
-- proposal that adds a construction keeps the building line alone.
function M.altitudeLine(proposal)
	return M.constructionLine(proposal) or M.edgeLine(proposal)
end

local appendLine = M.appendLine

-- 40456 chain ------------------------------------------------------------------
-- (The same block in every mod of FAMILY; only SELF and the line differ.)
-- A ResName carries no closure, and the engine calls the script where
-- nothing the GUI kept is seen, so the script our name replaces cannot be
-- handed over. The function's name carries it instead:
-- getProposalStringsAfterHpsRtr is our line after road_tunnel_ramp's, which
-- came after the pier spike's, which came after base's. Each mod of FAMILY
-- can so name any chain of the others, in the order they wrapped
-- getActionParams. A name from a mod outside FAMILY is left in place (its
-- lines stay, ours are not shown): we cannot call what we cannot name.
local FN = "getProposalStrings"
local BASE = "::/gui/construction/proposal_strings.script"
local FAMILY = {
	Hps = "hummer_pier_spike::/gui/hps_proposal.script",
	Cht = "hummer_construction_altitude_tooltip::/gui/cht_proposal.script",
	Rtr = "road_tunnel_ramp::/gui/rtr_proposal.script",
	Nova = "nova_simple_elevated_rail_road_tools::/gui/construction/tools/pier_batch_proposal.script",
}
local SELF = "Cht"

local function fnName(tags)
	return #tags == 0 and FN or FN .. "After" .. table.concat(tags)
end

-- "HpsRtr" -> { "Hps", "Rtr" }; nil when a tag is not in FAMILY or comes twice
local function splitTags(s)
	local tags, seen = {}, {}
	local rest = s:gsub("%u%l*", function(t) tags[#tags + 1] = t return "" end)
	if rest ~= "" then return nil end
	for _, t in ipairs(tags) do
		if not FAMILY[t] or seen[t] then return nil end
		seen[t] = true
	end
	return tags
end

-- The chain a ResName stands for, base's first ({} is base's alone); nil
-- for a name this block does not know.
local function chainOf(res)
	if type(res) ~= "string" then return nil end
	local file, fn = res:match("^(.-)@([%w_]+)$")
	if not file then return nil end
	if file == BASE then return fn == FN and {} or nil end
	for tag, f in pairs(FAMILY) do
		if file == f then
			local after = fn == FN and "" or fn:match("^" .. FN .. "After(%w+)$")
			local tags = after and splitTags(after)
			if not tags then return nil end
			for _, t in ipairs(tags) do
				if t == tag then return nil end
			end
			tags[#tags + 1] = tag
			return tags
		end
	end
	return nil
end

-- GUI side: the name to put in the action in place of prev; nil leaves prev.
-- A chain that already holds us (the same action seen again) is given back
-- as it is, so our line never comes twice and nothing calls itself.
function M.scriptFor(prev)
	local tags = chainOf(prev)
	if not tags then return nil end
	for _, t in ipairs(tags) do
		if t == SELF then return prev end
	end
	return FAMILY[SELF] .. "@" .. fnName(tags)
end

-- Cached, failures too: the script runs on every cursor move.
local loaded = {}
local function loadModule(path)
	if loaded[path] == nil then
		local ok, m = false, "no ug_require"
		-- A file of FAMILY sets the global data(), as this one does (see
		-- the end): the one there before is put back, as the engine may
		-- read it again. The key exists after that load, so putting it
		-- back creates no global.
		local saved = data
		if type(ug_require) == "function" then ok, m = pcall(ug_require, path) end
		if data ~= saved then pcall(function() data = saved end) end
		loaded[path] = ok and type(m) == "table" and m or false
		if not loaded[path] then
			report("load:" .. path, function() return "cannot load " .. path .. ": " .. tostring(m) end)
		end
	end
	return loaded[path] or nil
end

-- The function before ours: base's (Teal, loaded as base loads it) or the
-- last mod's, under its name for the chain before it.
local function previous(tags)
	local n = #tags
	if n == 0 then
		local m = loadModule(BASE .. ".tl")
		return m and m[FN]
	end
	local before = {}
	for i = 1, n - 1 do before[i] = tags[i] end
	local m = loadModule(FAMILY[tags[n]] .. ".lua")
	return m and m[fnName(before)]
end

-- The engine calls these on every cursor move: nothing in here may throw
-- into it. Failures only are logged (the pier spike also logs each first
-- call, for its e2e).
local function chained(tags, line)
	local name = fnName(tags)
	return function(proposal, proposalData)
		local base, got = {}, false
		local okP, prev = pcall(previous, tags)
		if okP and type(prev) == "function" then
			local ok, r = pcall(prev, proposal, proposalData)
			if ok and type(r) == "table" then
				base, got = r, true
			else
				report("preverr:" .. name, function() return "script: the previous lines failed in " .. name .. ": " .. tostring(r) end)
			end
		else
			report("prevres:" .. name, function() return "script: no previous script for " .. name .. ": " .. tostring(prev) end)
		end
		-- A mod before us that does not load or fails would take base's lines
		-- (Reputation) with it: base's alone are still better than none.
		if not got and #tags > 0 then
			local okB, b = pcall(previous, {})
			if okB and type(b) == "function" then
				local ok, r = pcall(b, proposal, proposalData)
				if ok and type(r) == "table" then base = r end
			end
		end
		local ok, l = pcall(line, proposal)
		if not ok then
			report("lineerr", function() return "script: altitude line failed: " .. tostring(l) end)
			l = nil
		end
		return appendLine(base, l)
	end
end

-- One function for every chain of the others that can come before us.
local function addChains(tags, line)
	M[fnName(tags)] = chained(tags, line)
	for tag in pairs(FAMILY) do
		local used = tag == SELF
		for _, t in ipairs(tags) do
			if t == tag then used = true end
		end
		if not used then
			local more = {}
			for i, t in ipairs(tags) do more[i] = t end
			more[#more + 1] = tag
			addChains(more, line)
		end
	end
end
addChains({}, M.altitudeLine)

M.chain = { chainOf = chainOf, fnName = fnName, FAMILY = FAMILY, BASE = BASE, FN = FN, SELF = SELF }

-- The engine reads a .script.lua through its global data() and nothing
-- else (40456 e2e 2026-12-04: a file that only returned M gave "function
-- data() not defined"); ug_require, as the GUI side and the next mod of
-- FAMILY load this file, reads the return value. base's init.lua logs (in
-- the GUI state: raises) an assignment that creates a global, and data may
-- be unset there, so the key is made with rawset first: data() then only
-- replaces a value, which init.lua does not see.
if data == nil and type(rawset) == "function" then pcall(rawset, _ENV or _G, "data", false) end
function data()
	return M
end

return M
