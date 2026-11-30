local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local itemTools = ServerStorage:WaitForChild("ItemTools")
local ItemCatalog = require(ReplicatedStorage.HolidayGame.Config.ItemCatalog)

local ItemToolService = {}

local ITEM_ID_ATTRIBUTE = "HolidayItemId"

local function findTemplate(itemId)
	if type(itemId) ~= "string" or itemId == "" then
		return nil
	end

	for _, category in ipairs(itemTools:GetChildren()) do
		if category:IsA("Folder") then
			local candidate = category:FindFirstChild(itemId)
			if candidate and candidate:IsA("Tool") then
				return candidate
			end
		end
	end

	return nil
end

local function getBackpack(player)
	if typeof(player) ~= "Instance"
		or not player:IsA("Player")
		or player.Parent ~= Players
	then
		return nil, "Player is not available."
	end

	local backpack = player:FindFirstChildOfClass("Backpack")
		or player:WaitForChild("Backpack", 10)
	if not backpack then
		return nil, "Player Backpack is unavailable."
	end

	return backpack
end

local function getManagedTools(player, itemId)
	local matches = {}

	local function collect(container)
		if not container then
			return
		end

		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool")
				and child:GetAttribute(ITEM_ID_ATTRIBUTE) == itemId
			then
				table.insert(matches, child)
			end
		end
	end

	collect(player:FindFirstChildOfClass("Backpack"))
	collect(player.Character)
	return matches
end

function ItemToolService:GetTemplate(itemId)
	return findTemplate(itemId)
end

function ItemToolService:GrantTools(player, itemId, amount)
	amount = amount or 1
	if type(amount) ~= "number" or amount <= 0 or amount % 1 ~= 0 then
		return false, "Tool amount must be a positive whole number."
	end

	local item = ItemCatalog.GetItem(itemId)
	if not item then
		return false, "Invalid ItemId."
	end
	if item.StorageType == "Session" then
		return true, 0
	end
	if item.StorageType ~= "Persistent" then
		return false, "Item has an invalid StorageType."
	end
	return true, 0
end

function ItemToolService:RemoveTools(player, itemId, amount)
	amount = amount or 1
	if type(amount) ~= "number" or amount <= 0 or amount % 1 ~= 0 then
		return false, "Tool amount must be a positive whole number."
	end

	local tools = getManagedTools(player, itemId)
	local removed = 0
	for index = 1, math.min(amount, #tools) do
		tools[index]:Destroy()
		removed += 1
	end

	return true, removed
end

function ItemToolService:ClearPlayerTools(player)
	if typeof(player) ~= "Instance"
		or not player:IsA("Player")
		or player.Parent ~= Players
	then
		return false, "Player is not available."
	end

	local removed = 0
	for _, container in ipairs({
		player:FindFirstChildOfClass("Backpack"),
		player.Character,
		player:FindFirstChild("StarterGear"),
	}) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") then
					child:Destroy()
					removed += 1
				end
			end
		end
	end

	return true, removed
end

function ItemToolService:SyncOwnedTools(player, ownedItems)
	if type(ownedItems) ~= "table" then
		return false, "OwnedItems must be a table."
	end

	local backpack, backpackError = getBackpack(player)
	if not backpack then
		return false, backpackError
	end

	for _, container in ipairs({backpack, player.Character}) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool")
					and type(child:GetAttribute(ITEM_ID_ATTRIBUTE)) == "string"
				then
					child:Destroy()
				end
			end
		end
	end

	for itemId, quantity in pairs(ownedItems) do
		if type(quantity) == "number" and quantity > 0 and quantity % 1 == 0 then
			local granted, grantError = self:GrantTools(player, itemId, quantity)
			if not granted then
				return false, grantError
			end
		end
	end

	return true
end

return ItemToolService
