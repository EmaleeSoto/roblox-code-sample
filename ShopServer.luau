local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local holidayGame = script.Parent
local PlayerDataService = require(holidayGame.Data.PlayerDataService)
local GiftService = require(holidayGame.Services.GiftService)
local InventoryService = require(holidayGame.Services.InventoryService)
local PurchaseService = require(holidayGame.Services.PurchaseService)

local remotes = ReplicatedStorage.HolidayGame.Remotes
local getCurrencyRemote = remotes.GetCurrency
local getGiftRecipientsRemote = remotes.GetGiftRecipients
local getPlayerInventoryRemote = remotes.GetPlayerInventory
local playerDataUpdatedRemote = remotes.PlayerDataUpdated
local purchaseGiftRemote = remotes.PurchaseGift
local purchaseItemRemote = remotes.PurchaseItem
local prepareGiftRemote = remotes.PrepareGift
local givePreparedGiftRemote = remotes.GivePreparedGift

getCurrencyRemote.OnServerInvoke = function(player)
	local currency = PlayerDataService:GetCurrency(player)
	if currency == nil then
		return {
			Success = false,
			Message = "Your profile is still loading.",
		}
	end

	return {
		Success = true,
		Currency = currency,
	}
end

getPlayerInventoryRemote.OnServerInvoke = function(player)
	local currency = PlayerDataService:GetCurrency(player)
	local ownedItems, inventoryError = InventoryService:GetOwnedItems(player)
	local receivedGifts, giftError = GiftService:GetReceivedGifts(player)

	if currency == nil or not ownedItems or not receivedGifts then
		return {
			Success = false,
			Message = inventoryError or giftError or "Your profile is still loading.",
		}
	end

	return {
		Success = true,
		Currency = currency,
		OwnedItems = ownedItems,
		ReceivedGifts = receivedGifts,
	}
end

-- Retained for compatibility with older code, but no longer used by ShopController.
getGiftRecipientsRemote.OnServerInvoke = function(player)
	local recipients = {}

	for _, otherPlayer in Players:GetPlayers() do
		if otherPlayer ~= player and PlayerDataService:GetData(otherPlayer) then
			table.insert(recipients, {
				UserId = otherPlayer.UserId,
				Name = otherPlayer.Name,
				DisplayName = otherPlayer.DisplayName,
			})
		end
	end

	table.sort(recipients, function(left, right)
		if left.DisplayName == right.DisplayName then
			return left.Name < right.Name
		end
		return left.DisplayName < right.DisplayName
	end)

	return {
		Success = true,
		Recipients = recipients,
	}
end

-- Direct shop gifting is intentionally retired. Keeping the RemoteFunction with
-- a rejecting handler prevents stale clients or exploit calls from purchasing gifts.
purchaseGiftRemote.OnServerInvoke = function(player)
	return {
		Success = false,
		Message = "Purchase items for yourself, then prepare them as gifts from your Holiday Bag.",
		Currency = PlayerDataService:GetCurrency(player),
	}
end

prepareGiftRemote.OnServerInvoke = function(player, itemId, wrapped, wrappingId)
	if type(itemId) ~= "string"
		or (wrapped ~= nil and type(wrapped) ~= "boolean")
		or (wrappingId ~= nil and type(wrappingId) ~= "string")
	then
		return {
			Success = false,
			Message = "Invalid gift preparation request.",
		}
	end

	local success, result = GiftService:PrepareGift(
		player,
		itemId,
		wrapped == true,
		wrappingId
	)
	if not success then
		return {
			Success = false,
			Message = result,
		}
	end

	return {
		Success = true,
		Message = result.Message,
		PreparedGiftId = result.PreparedGiftId,
		ItemId = result.ItemId,
		DisplayName = result.DisplayName,
		Wrapped = result.Wrapped,
	}
end

givePreparedGiftRemote.OnServerInvoke = function(player, preparedGiftId, recipientUserId)
	if type(preparedGiftId) ~= "string"
		or type(recipientUserId) ~= "number"
		or recipientUserId % 1 ~= 0
	then
		return {
			Success = false,
			Message = "Invalid gift transfer request.",
		}
	end

	local recipient = Players:GetPlayerByUserId(recipientUserId)
	if not recipient then
		return {
			Success = false,
			Message = "That player is no longer available.",
		}
	end

	local success, result = GiftService:TransferPreparedGift(
		player,
		recipient,
		preparedGiftId
	)
	if not success then
		return {
			Success = false,
			Message = result,
		}
	end

	return {
		Success = true,
		Message = result.Message,
		GiftId = result.GiftId,
		Owned = result.Owned,
		RecipientUserId = result.RecipientUserId,
	}
end

purchaseItemRemote.OnServerInvoke = function(player, shopId, itemId)
	if type(shopId) ~= "string" or type(itemId) ~= "string" then
		return {
			Success = false,
			Message = "Invalid purchase request.",
			Currency = PlayerDataService:GetCurrency(player),
		}
	end

	local success, result = PurchaseService:PurchaseItem(player, shopId, itemId)
	if not success then
		return {
			Success = false,
			Message = result,
			Currency = PlayerDataService:GetCurrency(player),
		}
	end

	if result.StorageType == "Persistent" then
		playerDataUpdatedRemote:FireClient(player, {
			Currency = result.Currency,
			ItemId = result.ItemId,
			Owned = result.Owned,
			StorageType = result.StorageType,
		})
	end

	return {
		Success = true,
		Message = result.Message,
		Currency = result.Currency,
		Owned = result.Owned,
		ItemId = result.ItemId,
		StorageType = result.StorageType,
		ToolsCreated = result.ToolsCreated,
		MaxUses = result.MaxUses,
		RemainingUses = result.RemainingUses,
	}
end
