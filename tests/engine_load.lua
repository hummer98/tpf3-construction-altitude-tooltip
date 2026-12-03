-- The engine's read of a .script.lua, and the 40456 chain across the four
-- mods of FAMILY. The same file is in each of the four mods' tests/.
--
-- Build 40456 reads the file named in getProposalStringsScript in a Lua
-- state of its own: it runs the file, then calls the global data() for the
-- table and the function after "@" (a file that only returned its table gave
-- "function data() not defined", e2e 2026-12-04). There, as in every state,
-- base's init.lua has a __newindex on _G that refuses (GUI) or logs (a mod's
-- script) any assignment creating a global. The env below is that _G at its
-- strictest: data unset, any created global an error.
-- Tabs here in all four mods, Nova too: the four copies stay byte for byte
-- the same, so one can be copied over the others.
local H = {}

H.VANILLA = "::/gui/construction/proposal_strings.script@getProposalStrings"
H.FN = "getProposalStrings"

function H.env(opts)
	opts = opts or {}
	local created = {}
	local env = setmetatable({}, {
		-- data never comes from the test's own globals: a data() left there
		-- by another load must not pass for this file's
		__index = function(_, k)
			if k == "data" then return nil end
			if opts.globals and opts.globals[k] ~= nil then return opts.globals[k] end
			return _G[k]
		end,
		__newindex = function(_, k)
			created[#created + 1] = k
			error("creating globals by assignment is not allowed (variable was " .. tostring(k) .. ")", 2)
		end,
	})
	rawset(env, "_G", env)
	if opts.data ~= nil then rawset(env, "data", opts.data) end
	return env, created
end

local function readFile(path)
	local f = assert(io.open(path))
	local src = f:read("*a")
	f:close()
	return src
end
H.readFile = readFile

-- src: the file's text. Returns true, the table data() gave, the env and the
-- chunk's own return; or false and what the engine would say.
function H.engineLoadSource(src, name, opts)
	local chunk, err = loadstring(src, "@" .. (name or "script"))
	if not chunk then return false, err end
	local env, created = H.env(opts)
	setfenv(chunk, env)
	local ok, ret = pcall(chunk)
	if not ok then return false, ret, env end
	if #created > 0 then return false, "created globals: " .. table.concat(created, ", "), env end
	local d = rawget(env, "data")
	if type(d) ~= "function" then return false, "function data() not defined", env end
	local okD, t = pcall(d)
	if not okD then return false, t, env end
	if type(t) ~= "table" then return false, "Expected table", env end
	return true, t, env, ret
end

function H.engineLoad(path, opts)
	return H.engineLoadSource(readFile(path), path, opts)
end

-- The file as it was before data() (b40456-proposal-script): the block at
-- the end that sets data() taken out, the table only returned.
function H.withoutData(src)
	local cut = src:find("\n%-%- The engine reads a %.script%.lua through its global data%(%)")
	assert(cut, "no data() block found")
	return src:sub(1, cut) .. "\nreturn M\n"
end

-- Every getProposalStrings… function of a table, as a set.
function H.chainNames(t)
	local out = {}
	for k, v in pairs(t) do
		if type(k) == "string" and type(v) == "function" and k:find("^" .. H.FN) then out[k] = true end
	end
	return out
end

-- The names a mod must define: base's and every chain of the other three,
-- each tag once (1 + 3 + 6 + 6 = 16).
function H.expectedNames(self, tags)
	local out = {}
	local function walk(chain, used)
		out[#chain == 0 and H.FN or H.FN .. "After" .. table.concat(chain)] = true
		for _, t in ipairs(tags) do
			if t ~= self and not used[t] then
				used[t] = true
				chain[#chain + 1] = t
				walk(chain, used)
				chain[#chain] = nil
				used[t] = nil
			end
		end
	end
	walk({}, {})
	return out
end

H.MODS = {
	{ tag = "Hps", dir = "hummer_pier_spike_1", file = "content/gui/hps_proposal.script.lua" },
	{ tag = "Cht", dir = "hummer_construction_altitude_tooltip_1", file = "content/gui/cht_proposal.script.lua" },
	{ tag = "Rtr", dir = "road_tunnel_ramp_1", file = "content/gui/rtr_proposal.script.lua" },
	{ tag = "Nova", dir = "nova_simple_elevated_rail_road_tools_custom_1",
		file = "content/gui/construction/tools/pier_batch_proposal.script.lua" },
}

local function exists(path)
	local f = io.open(path)
	if f then f:close() end
	return f ~= nil
end

-- The four mods' files: this one from root, the others from checkouts next
-- to it (the same suffix first, e.g. "-datafix" worktrees, then the plain
-- folder). Missing ones are listed, not failed: a lone checkout still tests.
function H.findFamily(root, selfTag)
	local p = io.popen('cd "' .. root .. '" && pwd')
	local abs = p:read("*l")
	p:close()
	local parent, name = abs:match("^(.*)/([^/]+)$")
	local suffix = ""
	for _, m in ipairs(H.MODS) do
		if m.tag == selfTag and name:sub(1, #m.dir) == m.dir then suffix = name:sub(#m.dir + 1) end
	end
	local found, missing = {}, {}
	for _, m in ipairs(H.MODS) do
		local path
		if m.tag == selfTag then
			path = abs .. "/" .. m.file
		else
			for _, d in ipairs({ m.dir .. suffix, m.dir }) do
				if not path and exists(parent .. "/" .. d .. "/" .. m.file) then path = parent .. "/" .. d .. "/" .. m.file end
			end
		end
		if path then found[m.tag] = path else missing[#missing + 1] = m.tag end
	end
	return found, missing
end

local function permutations(tags)
	local out = {}
	local function walk(chain, used)
		if #chain > 0 then
			local c = {}
			for i, t in ipairs(chain) do c[i] = t end
			out[#out + 1] = c
		end
		for _, t in ipairs(tags) do
			if not used[t] then
				used[t] = true
				chain[#chain + 1] = t
				walk(chain, used)
				chain[#chain] = nil
				used[t] = nil
			end
		end
	end
	walk({}, {})
	return out
end
H.permutations = permutations

-- Loads the four files the engine's way and checks they fit together: the
-- same FAMILY, the 16 names each, every order the GUI sides can wrap in
-- names a function the mod named defines, and calling it gives base's line
-- first. Errors on a mismatch; returns the tags found and missing.
function H.checkFamily(root, selfTag)
	local found, missing = H.findFamily(root, selfTag)
	local REP = "Reputation: -3%"
	local globals = { debugPrint = function() end, print = function() end }
	local mods, tags = {}, {}
	for _, m in ipairs(H.MODS) do tags[#tags + 1] = m.tag end
	local family
	for _, m in ipairs(H.MODS) do
		local path = found[m.tag]
		if path then
			local ok, t = H.engineLoad(path, { globals = globals })
			assert(ok, m.tag .. ": " .. tostring(t))
			mods[m.tag] = t
			local f = assert((t.chain or t.core or {}).FAMILY, m.tag .. ": no FAMILY")
			if family then
				for _, k in ipairs(tags) do assert(f[k] == family[k], m.tag .. ": FAMILY." .. k .. " differs") end
			else
				family = f
			end
			local want, got = H.expectedNames(m.tag, tags), H.chainNames(t)
			local n = 0
			for k in pairs(want) do
				n = n + 1
				assert(got[k], m.tag .. ": no " .. k)
			end
			for k in pairs(got) do assert(want[k], m.tag .. ": extra " .. k) end
			assert(n == 16, m.tag .. ": " .. n .. " names")
		end
	end
	globals.ug_require = function(name)
		if name == "::/gui/construction/proposal_strings.script.tl" then
			return { getProposalStrings = function() return { REP } end }
		end
		for tag, t in pairs(mods) do
			if family[tag] .. ".lua" == name then return t end
		end
		error("module '" .. name .. "' not found")
	end
	local here = {}
	for _, m in ipairs(H.MODS) do
		if mods[m.tag] then here[#here + 1] = m.tag end
	end
	for _, order in ipairs(permutations(here)) do
		local res = H.VANILLA
		for _, tag in ipairs(order) do
			local nextRes = mods[tag].scriptFor(res)
			assert(nextRes, tag .. " cannot chain after " .. res)
			assert(nextRes:sub(1, #family[tag] + 1) == family[tag] .. "@", nextRes)
			res = nextRes
		end
		local file, fn = res:match("^(.-)@(%w+)$")
		local owner
		for tag, f in pairs(family) do
			if f == file then owner = tag end
		end
		local t = assert(mods[owner], res)
		assert(type(t[fn]) == "function", "no " .. res)
		local out = t[fn]({}, {})
		assert(type(out) == "table" and out[1] == REP, table.concat(order) .. ": base's line not first")
	end
	return here, missing
end

return H
