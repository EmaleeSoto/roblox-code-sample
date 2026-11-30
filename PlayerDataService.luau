local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerDataService = {}

local DATASTORE_NAME = "HolidayPlayerData_v1"
local MAX_ATTEMPTS = 3
local RETRY_DELAY_SECONDS = 1

local playerDataStore = DataStoreService:GetDataStore(DATASTORE_NAME)
local currencyChangedRemote = ReplicatedStorage:WaitForChild("HolidayGame")
	:WaitForChild("Remotes")
	:WaitForChild("CurrencyChanged")
local profiles = {}
local loading = {}

local DEFAULT_DATA = {
	Currency = 1000,
	OwnedItems = {},
	ReceivedGifts = {},
	OwnedWearables = {},
	EquippedWearables = {},
}

local function deepCopy(value)
	if type(value) ~= "table" then
		return value
	end

	local copy = {}
	for key, nestedValue in pairs(value) do
		copy[deepCopy(key)] = deepCopy(nestedValue)
	end
	return copy
end

local function reconcile(data, defaults)
	for key, defaultValue in pairs(defaults) do
		local currentValue = data[key]

		if currentValue == nil then
			data[key] = deepCopy(defaultValue)
		elseif type(defaultValue) == "table" and type(currentValue) == "table" then
			reconcile(currentValue, defaultValue)
		end
	end

	return data
end

local function isValidCurrencyValue(value)
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value >= 0
		and value % 1 == 0
end

local function warnInvalidCurrency(player, operation, value)
	warn(string.format(
		"[PlayerDataService] Rejected %s for %s (%d): invalid currency value %s",
		operation,
		player.Name,
		player.UserId,
		tostring(value)
	))
end

local function runWithRetries(callback)
	local lastError

	for attempt = 1, MAX_ATTEMPTS do
		local success, result = pcall(callback)
		if success then
			return true, result
		end

		lastError = result
		if attempt < MAX_ATTEMPTS then
			task.wait(RETRY_DELAY_SECONDS * attempt)
		end
	end

	return false, lastError
end

function PlayerDataService:LoadPlayerAsync(player)
	if profiles[player] then
		return true
	end

	if loading[player] then
		while loading[player] do
			task.wait()
		end
		return profiles[player] ~= nil
	end

	loading[player] = true
	local key = tostring(player.UserId)

	local success, savedData = runWithRetries(function()
		return playerDataStore:GetAsync(key)
	end)

	if not success then
		loading[player] = nil
		warn(string.format(
			"[PlayerDataService] Failed to load profile for %s (%d): %s",
			player.Name,
			player.UserId,
			tostring(savedData)
		))
		return false, savedData
	end

	local profile
	if savedData == nil then
		profile = deepCopy(DEFAULT_DATA)
	elseif type(savedData) == "table" then
		profile = reconcile(savedData, DEFAULT_DATA)
	else
		loading[player] = nil
		local message = "saved profile was not a table"
		warn(string.format(
			"[PlayerDataService] Failed to load profile for %s (%d): %s",
			player.Name,
			player.UserId,
			message
		))
		return false, message
	end

	if player.Parent == nil then
		loading[player] = nil
		return false, "player left before profile finished loading"
	end

	profiles[player] = profile
	loading[player] = nil
	return true
end

function PlayerDataService:SavePlayerAsync(player, releaseProfile)
	local profile = profiles[player]
	if not profile then
		return true
	end

	local snapshot = deepCopy(profile)
	local key = tostring(player.UserId)

	local success, saveError = runWithRetries(function()
		playerDataStore:UpdateAsync(key, function()
			return snapshot
		end)
	end)

	if not success then
		warn(string.format(
			"[PlayerDataService] Failed to save profile for %s (%d): %s",
			player.Name,
			player.UserId,
			tostring(saveError)
		))
		return false, saveError
	end

	if releaseProfile and profiles[player] == profile then
		profiles[player] = nil
	end

	return true
end

function PlayerDataService:ReleasePlayer(player)
	profiles[player] = nil
	loading[player] = nil
end

function PlayerDataService:GetData(player)
	return profiles[player]
end

function PlayerDataService:GetCurrency(player)
	local profile = profiles[player]
	return profile and profile.Currency or nil
end

function PlayerDataService:SetCurrency(player, amount)
	local profile = profiles[player]
	if not profile then
		warn(string.format(
			"[PlayerDataService] Cannot set currency before profile loads for %s (%d)",
			player.Name,
			player.UserId
		))
		return false
	end

	if not isValidCurrencyValue(amount) then
		warnInvalidCurrency(player, "SetCurrency", amount)
		return false
	end

	if profile.Currency == amount then
		return true
	end

	profile.Currency = amount
	if player.Parent == Players then
		currencyChangedRemote:FireClient(player, amount)
	end
	return true
end

function PlayerDataService:AddCurrency(player, amount)
	if not isValidCurrencyValue(amount) then
		warnInvalidCurrency(player, "AddCurrency", amount)
		return false
	end

	local currentCurrency = self:GetCurrency(player)
	if currentCurrency == nil then
		warn(string.format(
			"[PlayerDataService] Cannot add currency before profile loads for %s (%d)",
			player.Name,
			player.UserId
		))
		return false
	end

	return self:SetCurrency(player, currentCurrency + amount)
end

function PlayerDataService:RemoveCurrency(player, amount)
	if not isValidCurrencyValue(amount) then
		warnInvalidCurrency(player, "RemoveCurrency", amount)
		return false
	end

	local currentCurrency = self:GetCurrency(player)
	if currentCurrency == nil then
		warn(string.format(
			"[PlayerDataService] Cannot remove currency before profile loads for %s (%d)",
			player.Name,
			player.UserId
		))
		return false
	end

	if amount > currentCurrency then
		warn(string.format(
			"[PlayerDataService] Rejected RemoveCurrency for %s (%d): balance %d is less than %d",
			player.Name,
			player.UserId,
			currentCurrency,
			amount
		))
		return false
	end

	return self:SetCurrency(player, currentCurrency - amount)
end

return PlayerDataService
