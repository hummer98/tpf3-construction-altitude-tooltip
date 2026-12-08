-- Adds "Altitude: N m" to the build-cursor tooltip: the placement point of
-- a construction, and the dragged end of a road or a track (mod setting).
--
-- The cost line under the cursor is drawn by the C++ ConstructionAction; the
-- only Lua extension point is the action's getProposalStringsFn (base uses it
-- for the "Reputation: -x%" line, construction_react_util.tl). The action is
-- built by the exported construction_react_util.getActionParams, which
-- construction.tl calls through the module table, so wrapping that function
-- before the UI starts reaches every tool without overriding a base file.
-- Other installed mods (Gleisbauanzeige, UI Overhaul) wrap the same function;
-- we chain to whatever was there and keep their lines. Build 40456 changed
-- the port (below).
-- Build 40456 replaced getProposalStringsFn with getProposalStringsScript, a
-- script the engine calls in a state of its own: the line and that script
-- are in cht_proposal.script.lua, loaded here for 40444 and for the name.
-- base's init.lua stops a GUI script that assigns a global, so the only one
-- here is data(), which the UI loader reads this file for (loaded that way
-- it logs nothing on 40456); nothing else may load this file.
-- cht_proposal.script.lua sets data() for the engine when this require
-- loads it; the data() at the end of this file comes after, so the UI loader
-- still gets this one.
local proposal = require "hummer_construction_altitude_tooltip::/gui/cht_proposal.script.lua"

-- 40444: wrap the function the action carries.
local function wrapAction(action)
	local original = action.getProposalStringsFn
	action.getProposalStringsFn = function(p, proposalData)
		local base = original and original(p, proposalData) or {}
		local ok, line = pcall(proposal.altitudeLine, p)
		if not ok then
			proposal.report("err", "altitude line failed: " .. tostring(line))
			line = nil
		end
		return proposal.appendLine(base, line)
	end
end

-- 40456: put our script's name in place of the one there. The name says
-- which script was there before ours, so ours calls it first and its lines
-- stay (cht_proposal.script.lua, "40456 chain"). A name we cannot chain
-- after is left in place, so its lines stay and ours are not shown.
local function useScript(action, current)
	local ours = proposal.scriptFor(current)
	if not ours then
		proposal.report("unknown:" .. tostring(current),
			"script " .. tostring(current) .. " is not one we can chain after: left in place, no altitude line")
		return
	end
	action.getProposalStringsScript = ours
end

-- 40444 has only the Fn port; reading the missing Script field of the
-- engine's action type may throw rather than give nil. This runs inside
-- every tool's getActionParams, so nothing here may throw into it.
local function hook(action)
	local ok, script = pcall(function() return action.getProposalStringsScript end)
	if ok and script ~= nil then
		local okU, err = pcall(useScript, action, script)
		if not okU then proposal.report("useerr", "setting the script failed: " .. tostring(err)) end
	else
		wrapAction(action)
	end
end

-- Road and track tools get the line too (the dragged end's altitude)
-- unless the player hid it in the mod settings: then those actions are left
-- as they are, so another mod's line for them (Track & Road Build Info)
-- stays alone. Read once: params are fixed for a loaded game. Unreadable
-- params keep the default (shown), logged once.
local edgeWanted -- nil until read
local function wantEdge()
	if edgeWanted == nil then
		local ok, all = proposal.readModParams()
		if not ok then
			proposal.report("params", "mod params unreadable, road/track line kept on: " .. tostring(all))
			edgeWanted = true
		else
			edgeWanted = proposal.edgeLineWanted(all)
		end
	end
	return edgeWanted
end

-- Field reads under pcall: this runs inside every tool's getActionParams.
local function field(action, key)
	local ok, v = pcall(function() return action[key] end)
	return ok and v or nil
end

local function wanted(action)
	if field(action, "constructionBuilder") ~= nil then return true end
	if field(action, "streetEdgeBuilder") ~= nil or field(action, "trackEdgeBuilder") ~= nil then
		return wantEdge()
	end
	return false
end

local function install()
	local cru = ug_require "::/gui/construction/construction_react_util.tl"
	if cru.__chtInstalled then return end
	local originalGetActionParams = cru.getActionParams
	local wrapped = setmetatable({}, { __mode = "k" })
	cru.getActionParams = function(...)
		local result = originalGetActionParams(...)
		local action = result and result.constructionActionParams
		if action and not wrapped[action] and wanted(action) then
			wrapped[action] = true
			hook(action)
		end
		return result
	end
	cru.__chtInstalled = true
end

function data()
	return {
		prepare = function(_replacementApi)
			local ok, err = pcall(install)
			if not ok then debugPrint("[CHT] install failed: " .. tostring(err)) end
		end,
	}
end
