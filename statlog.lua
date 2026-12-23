local api = require("api")

-- Logs the stats of every party/raid member to file, split the way PlayerDB splits players: one file
-- per first two letters of the name ("Madpeter" -> raidstats/Players/ma.dat), each holding
-- playername = { stats }, values stored as strings. Each stat keeps the highest value seen; an entry is
-- only rewritten when at least one stat beats its stored value.
local statlog = {}

local PLAYERS_DIR = "raidstats/Players/"
-- same as PlayerDB: the addon api can't list files, so the index names every file written (a reset
-- empties those and the index), and the count holds how many players are logged
local INDEX_PATH = PLAYERS_DIR .. "_files.dat"
local COUNT_PATH = PLAYERS_DIR .. "_count.dat"
local MAX_TEAM_MEMBERS = 50
-- TEAM_MEMBERS_CHANGED fires in bursts and member info is not always ready yet: wait, then scan once
local SCAN_DELAY_MS = 2000
-- keep scanning while enabled, for gear/buff changes and members who were out of range
local RESCAN_DELAY_MS = 3 * 60 * 1000

-- entry field for each index of the table GetData returns (see main.lua)
local FIELDS = {
	"melee_attack",
	"ranged_attack",
	"magic_attack",
	"healing_power",
	"melee_health",
	"ranged_health",
	"magic_health",
	"normalized_melee_attack",
	"normalized_ranged_attack",
	"normalized_magic_attack",
	"normalized_healing_power",
	"normalized_melee_health",
	"normalized_ranged_health",
	"normalized_magic_health",
	"ode",
	"normalized_ode",
}

local getData = nil
local version = "unknown"
local enabled = false
local eventWindow = nil
-- DoIn can't be cancelled: bumped to make every older timer skip
local timerId = 0
local soonPending = false

local function runSafe(fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		api.Log:Info("[Raid Stats] logging error: " .. tostring(err))
	end
end

local function playerPath(name)
	local prefix = string.lower(string.sub(name, 1, 2))
	if not string.find(prefix, "^%w%w$") then
		prefix = "_other"
	end
	return PLAYERS_DIR .. prefix .. ".dat"
end

-- Returns name, stats (field -> whole number) and class (or nil), errors when the member can't be read (e.g. out of range).
local function readMember(unit)
	local name = api.Unit:GetUnitNameById(api.Unit:GetUnitId(unit))
	if type(name) ~= "string" or name == "" then
		error("no name for " .. unit)
	end
	local data = getData(unit)
	local values = {}
	for i, field in ipairs(FIELDS) do
		local value = math.floor(data[i] + 0.5)
		-- full damage immunity divides by zero: infinity (or nan) would stay the highest forever
		if value == value and value < math.huge and value > -math.huge then
			values[field] = value
		end
	end
	local ok, class = pcall(function()
		return api.Ability:GetUnitClassName(unit)
	end)
	if not ok or type(class) ~= "string" or class == "" then
		class = nil
	end
	return name, values, class
end

local function readTable(path)
	local tbl = api.File:Read(path)
	if type(tbl) ~= "table" then
		return {}
	end
	return tbl
end

-- Returns the players in a file (name -> entry), and true when the file still held the old format
-- (a list of entries with a name field) and so needs writing back.
local function readPlayers(path)
	local players = {}
	local converted = false
	for key, entry in pairs(readTable(path)) do
		if type(key) == "number" then
			converted = true
			if type(entry) == "table" and type(entry.name) == "string" then
				players[entry.name] = entry
				entry.name = nil
			end
		else
			players[key] = entry
		end
	end
	return players, converted
end

local function convertOldFiles()
	for _, path in ipairs(readTable(INDEX_PATH)) do
		local players, converted = readPlayers(path)
		if converted then
			api.File:Write(path, players)
		end
	end
end

-- Adds the files used by a scan to the index and the new players to the count. Read from disk every
-- time, never cached: another addon (PlayerDB) may have reset the folder since the last scan.
local function updateIndex(files, added)
	local index = readTable(INDEX_PATH)
	local known = {}
	for _, path in ipairs(index) do
		known[path] = true
	end
	-- an empty index means the folder was reset (or is new), so an old count no longer applies
	local count = 0
	if #index > 0 then
		count = tonumber(readTable(COUNT_PATH).players) or 0
	end
	local newFiles = false
	local newPlayers = 0
	for path, players in pairs(files) do
		if known[path] then
			newPlayers = newPlayers + (added[path] or 0)
		else
			-- not indexed yet, so none of its players are counted yet
			index[#index + 1] = path
			newFiles = true
			for _ in pairs(players) do
				newPlayers = newPlayers + 1
			end
		end
	end
	if newFiles then
		api.File:Write(INDEX_PATH, index)
	end
	if newFiles or newPlayers > 0 then
		api.File:Write(COUNT_PATH, {
			players = string.format("%.0f", count + newPlayers),
			addon_version = version,
		})
	end
end

local function scan()
	local now = tonumber(api.Time:GetLocalTime())
	local seen = now and string.format("%.0f", now) or nil
	-- each file is read and written at most once per scan
	local files = {} -- path -> players
	local dirty = {}
	local added = {} -- path -> new players
	for i = 1, MAX_TEAM_MEMBERS do
		local unit = "team" .. i
		if api.Unit:GetUnitId(unit) ~= nil then
			-- one unreadable member must not stop the rest
			local ok, name, values, class = pcall(readMember, unit)
			if ok then
				local path = playerPath(name)
				local players = files[path]
				if players == nil then
					local converted
					players, converted = readPlayers(path)
					files[path] = players
					if converted then
						dirty[path] = true
					end
				end
				local entry = players[name]
				local changed = entry == nil
				if entry == nil then
					entry = { first_seen = seen }
					players[name] = entry
					added[path] = (added[path] or 0) + 1
				end
				for key, value in pairs(values) do
					local best = tonumber(entry[key])
					if best == nil or value > best then
						entry[key] = string.format("%.0f", value)
						changed = true
					end
				end
				if changed then
					-- the class they had when they last set a new high
					entry.class = class or entry.class
					entry.info_seen = seen
					entry.addon_version = version
					dirty[path] = true
				end
			end
		end
	end
	for path in pairs(dirty) do
		api.File:Write(path, files[path])
	end
	updateIndex(files, added)
end

local function queueScan(delay)
	timerId = timerId + 1
	local id = timerId
	api:DoIn(delay, function()
		if id ~= timerId or not enabled then
			return
		end
		soonPending = false
		runSafe(scan)
		queueScan(RESCAN_DELAY_MS)
	end)
end

local function queueScanSoon()
	if soonPending then
		return
	end
	soonPending = true
	queueScan(SCAN_DELAY_MS)
end

-- getDataFn(unit) returns the stats table described by FIELDS.
function statlog.Setup(getDataFn, addonVersion)
	getData = getDataFn
	version = addonVersion
end

function statlog.Enable()
	if enabled then
		return
	end
	enabled = true
	runSafe(convertOldFiles)
	-- own hidden window: api.On keeps one callback per event across all addons
	eventWindow = api.Interface:CreateEmptyWindow("raidStatsLogEvents")
	eventWindow:Show(false)
	eventWindow:SetHandler("OnEvent", function(this, event)
		if event == "TEAM_MEMBERS_CHANGED" then
			queueScanSoon()
		end
	end)
	eventWindow:RegisterEvent("TEAM_MEMBERS_CHANGED")
	-- may already be in a raid
	queueScanSoon()
end

function statlog.Disable()
	enabled = false
	soonPending = false
	timerId = timerId + 1
	if eventWindow ~= nil then
		eventWindow:ReleaseHandler("OnEvent")
		api.Interface:Free(eventWindow)
		eventWindow = nil
	end
end

return statlog
