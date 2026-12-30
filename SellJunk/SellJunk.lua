SellJunk = LibStub("AceAddon-3.0"):NewAddon("SellJunk", "AceConsole-3.0","AceEvent-3.0")
local addon	= LibStub("AceAddon-3.0"):GetAddon("SellJunk")
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")

local addonName, addonTable = ...
local L = addonTable.L
local _

addon.optionsFrame = {}
local options = nil

local sellButton = CreateFrame("Button", nil, MerchantFrame.ButtonHolder, "UIPanelButtonTemplate")
addon.sellButton = sellButton
sellButton:Hide()
sellButton:SetText(L["Sell Junk"])
sellButton:SetMotionScriptsWhileDisabled(true)

local function LayoutSellButton()
  sellButton:ClearAllPoints()
  if MerchantExtraCurrencyInset:IsShown() then
    sellButton:SetPoint("LEFT", MerchantFrameTab2, "RIGHT", 12, 0)
    sellButton:SetPoint("RIGHT", MerchantFrame, "BOTTOMRIGHT", -5, -15)
  else
    sellButton:SetPoint("BOTTOMLEFT", 5, 4)
    sellButton:SetPoint("BOTTOMRIGHT", MerchantMoneyInset, "BOTTOMLEFT", -5, 0)
  end
end

local function UpdateSellButton()
  if not addon.atMerchant or MerchantFrame.selectedTab ~= 1 then
    sellButton:Hide()
    return
  end
  local stacks, total = addon:GetSalePreview()
  sellButton:SetEnabled(stacks > 0)
  sellButton:Show()
  if GameTooltip:IsOwned(sellButton) then
    GameTooltip:SetText(L["Sell Junk"].." (SellJunk)")
    GameTooltip:AddLine(L["Stacks for sale"]..": "..stacks)
    if total > 0 then GameTooltip:AddLine(GetMoneyString(total)) end
    GameTooltip:Show()
  end
end

local function HideSaleTooltip(this)
  if GameTooltip:IsOwned(this) then GameTooltip:Hide() end
end

sellButton:SetScript("OnClick", function()
  if MerchantFrame.selectedTab == 1 then addon:Sell() end
end)
sellButton:SetScript("OnEnter", function(this)
  GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
  UpdateSellButton()
end)
sellButton:SetScript("OnLeave", HideSaleTooltip)
sellButton:SetScript("OnHide", HideSaleTooltip)
hooksecurefunc("MerchantFrame_UpdateCurrencies", LayoutSellButton)
hooksecurefunc("MerchantFrame_Update", UpdateSellButton)

-- upvalues
local floor = floor
local pairs = pairs
local wipe = wipe
local DeleteCursorItem = DeleteCursorItem
local GetContainerItemInfo = GetContainerItemInfo
local GetItemInfo = GetItemInfo
local PickupContainerItem = PickupContainerItem
local PickupMerchantItem = PickupMerchantItem
local GetContainerNumSlots = GetContainerNumSlots
local GetContainerItemLink = GetContainerItemLink


function addon:OnInitialize()
  self:RegisterChatCommand("selljunk", "HandleSlashCommands")
  self:RegisterChatCommand("sj", "HandleSlashCommands")

  self.db = LibStub("AceDB-3.0"):New("SellJunkDB")
  self.db:RegisterDefaults({
    char = {
      auto = false,
			max12 = true,
			printGold = true,
      showSpam = true,
    },
    global = {
      exceptions = {},
    }
  })

  self:PopulateOptions()
  AceConfigRegistry:RegisterOptionsTable("SellJunk", options)
  addon.optionsFrame = AceConfigDialog:AddToBlizOptions("SellJunk", nil, nil, "general")
end

function addon:OnEnable()
  self:RegisterEvent("MERCHANT_SHOW")
  self:RegisterEvent("MERCHANT_CLOSED")
  self.total = 0
end

function addon:MERCHANT_SHOW()	
  self.atMerchant = true
  if self.db.char.auto then
    self:Sell()
  end
  UpdateSellButton()
end

function addon:MERCHANT_CLOSED()
  self.atMerchant = nil
  sellButton:Hide()
end

function addon:AddProfit(profit)
	if profit then
		self.total = self.total + profit
	end
end

local function ExcludedBag(bag)
  if bag == 0 then return C_Container.GetBackpackSellJunkDisabled() end
  return C_Container.GetBagSlotFlag(bag, Enum.BagSlotFlags.ExcludeJunkSell)
end

local function VisitJunk(self, selling, limit, visit)
  local stacks, total = 0, 0
  for bag = 0, NUM_BAG_SLOTS do
    local slots = not ExcludedBag(bag) and GetContainerNumSlots(bag) or 0
    for slot = 1, slots do
      local _, count, locked, quality, _, _, link = GetContainerItemInfo(bag, slot)
      if link and not locked and count and count > 0 then
        local _, _, cached, _, _, _, _, _, _, _, price = GetItemInfo(link)
        if cached and (not quality or quality < 0 or quality == cached) and self:CheckItemIsJunk(link, cached)
            and (not selling or (price and price > 0)) then
          if visit and not visit(self, bag, slot, link, selling) then
            return stacks, total
          end
          stacks = stacks + 1
          total = total + (price or 0) * count
          if limit and stacks >= limit then return stacks, total end
        end
      end
    end
  end
  return stacks, total
end

local function HandleItem(self, bag, slot, link, selling)
  if GetCursorInfo() or ExcludedBag(bag) or (selling and (not self.atMerchant or not MerchantFrame:IsVisible())) then return end
  local id = tonumber(link:match("item:(%d+)"))
  if not id or GetContainerItemLink(bag, slot) ~= link then return end
  PickupContainerItem(bag, slot)
  local kind, cursorID, cursorLink = GetCursorInfo()
  if kind ~= "item" or cursorID ~= id or (cursorLink and cursorLink ~= link) then return end
  if selling then
    if not self.atMerchant or not MerchantFrame:IsVisible() then return end
    PickupMerchantItem(0)
  else
    DeleteCursorItem()
  end
  if GetCursorInfo() then return end
  if self.db.char.showSpam then
    self:Print((selling and L["Sold"] or L["Destroyed"])..": "..link)
  end
  return true
end

function addon:GetSalePreview()
  return VisitJunk(self, true, self.db.char.max12 and 12)
end

function addon:Sell()
  if not self.atMerchant or not MerchantFrame:IsVisible() or GetCursorInfo() then return end
  local _, total = VisitJunk(self, true, self.db.char.max12 and 12, HandleItem)
  self:AddProfit(total)
  if self.db.char.printGold then self:PrintGold() end
  self.total = 0
end

--------------------------------------------------
-- Destroys items: see CheckItemIsJunk comments --
--------------------------------------------------
function addon:Destroy(count)
  local limit = tonumber(count)
  if count ~= nil and (not limit or limit < 1 or limit ~= floor(limit) or limit == math.huge) then
    self:Print(L["Command accepts only a positive number."])
    return
  end
  if not GetCursorInfo() then
    VisitJunk(self, false, limit, HandleItem)
  end
end

function addon:PrintGold()
  if self.total > 0 then
		self:Print(L["Gained"]..": "..GetMoneyString(self.total))
	end
end

-------------------------------------------------------------------------------------------------------
-- Junk condition:                                                                                   --
--   - grey quality, unless it's in exception list                                                   --
--   - better than grey quality, if it's in exception list                                           --
-------------------------------------------------------------------------------------------------------
function addon:CheckItemIsJunk(item, quality)
  if not item then return false end
  quality = quality or select(3, GetItemInfo(item))
  if not quality or quality < 0 then return false end
  return (quality == 0) ~= self:isException(item, quality)
end

local function ItemKey(link)
  if type(link) ~= "string" then return end
  link = strtrim(link)
  if link == "" then return end
  if link:find("|H", 1, true) then
    local id, name = link:match("|Hitem:(%d+)[^|]*|h%[(.-)%]|h")
    if id and id ~= "0" and name ~= "" then return strlower(name), id end
    return
  end
  return strlower(link)
end

local function ExceptionIndex(self, link, quality)
  local name, id = ItemKey(link)
  if not name then return end
  local byName
  for k, v in pairs(self.db.global.exceptions) do
    local entry, key = ItemKey(v)
    if id and id == key then return k end
    if name == entry then
      if not id and not key then return k end
      if not id or not key then byName = k end
    end
  end
  if byName and (not id or (quality or select(3, GetItemInfo(link))) == 0) then return byName end
end

function addon:Add(link)
  local name = ItemKey(link)
  if not name or ExceptionIndex(self, link) then return end
  local exceptions = self.db.global.exceptions
  exceptions[#exceptions + 1] = strtrim(link)
  UpdateSellButton()
  self:Print(L["Added"]..": "..link)
end

function addon:Rem(link)
  local index = ExceptionIndex(self, link)
  if index then
    tremove(self.db.global.exceptions, index)
    UpdateSellButton()
    self:Print(L["Removed"]..": "..link)
  end
end

function addon:isException(link, quality)
  return ExceptionIndex(self, link, quality) ~= nil
end

function addon:ClearDB()
  wipe(self.db.global.exceptions)
  UpdateSellButton()
  self:Print(L["Exceptions succesfully cleared."])
end

function addon:HandleSlashCommands(input)
  local arg1, arg2 = self:GetArgs(input, 2, 1, input)
  if arg1 == 'destroy' then
    self:Destroy(arg2)
  elseif arg1 == 'add' and arg2 ~= nil then
    if arg2:find('|Hitem') == nil then
      self:Print(L["Command accepts only itemlinks."])
    else
      self:Add(arg2, true)
    end
  elseif (arg1 == 'rem' or arg1 == 'remove') and arg2 ~= nil then
    if arg2:find('|Hitem') == nil then
      self:Print(L["Command accepts only itemlinks."])
    else
      self:Rem(arg2, true)
    end
  else
    InterfaceOptionsFrame_OpenToCategory(addon.optionsFrame)
  end
end

function addon:PopulateOptions()
	if not options then
		options = {
			order = 1,
			type  = "group",
			name  = "SellJunk",
			args  = {
				general = {
					order	= 1,
					type	= "group",
					name	= "global",
					args	= {
						divider1 = {
							order	= 1,
							type	= "description",
							name	= "",
						},
						auto = {
							order	= 2,
							type 	= "toggle",
							width 	= "double",
							name 	= L["Automatically sell junk"],
							desc 	= L["Toggles the automatic selling of junk when the merchant window is opened."],
							get 	= function() return addon.db.char.auto end,
							set 	= function() self.db.char.auto = not self.db.char.auto end,
						},
						divider2 = {
							order	= 3,
							type	= "description",
							name	= "",
						},

						max12 = {
							order = 4,
							type  = "toggle",
							width = "double",
							name  = L["Sell max. 12 items"],
							desc  = L["This is failsafe mode. Will sell only 12 items in one pass. In case of an error, all items can be bought back from vendor."],
							get 	= function() return addon.db.char.max12 end,
							set 	= function()
								self.db.char.max12 = not self.db.char.max12
								UpdateSellButton()
							end,
						},
						divider3 = {
							order	= 5,
							type	= "description",
							name	= "",
						},
						printGold = {
							order = 6,
							type  = "toggle",
							width = "double",
							name  = L["Show gold gained"],
							desc  = L["Shows gold gained from selling trash."],
							get 	= function() return addon.db.char.printGold end,
							set 	= function() self.db.char.printGold = not self.db.char.printGold end,
						},
						divider4 = {
							order	= 7,
							type	= "description",
							name	= "",
						},
						showSpam = {
							order = 8,
							type  = "toggle",
							width = "double",
							name  = L["Show 'item sold' spam"],
							desc  = L["Prints itemlinks to chat, when automatically selling items."],
							get   = function() return addon.db.char.showSpam end,
							set   = function() addon.db.char.showSpam = not addon.db.char.showSpam end,
						},
						divider6 = {
							order	= 11,
							type	= "header",
							name	= L["Clear exceptions"],
						},
						clearglobal = {
							order	= 12,
							type 	= "execute",
							name 	= L["Clear"],
							desc  = L["Removes all exceptions."],
							func 	= function() addon:ClearDB() end,
						},
						divider7 = {
							order	= 13,
							type	= "description",
							name	= "",
						},
						header1 = {
							order	= 14,
							type	= "header",
							name	= L["Exceptions"],
						},
						note1 = {
							order = 15,
							type 	= "description",
							name	= L["Drag item into this window to add/remove it from exception list"],
						},
						add = {
							order	= 16,
							type 	= "input",
							name 	= L["Add item"]..':',
							usage = L["<Item Link>"],
							get 	= false,
							set 	= function(info, v) addon:Add(v) end,
						},
						rem = {
							order	= 17,
							type 	= "input",
							name 	= L["Remove item"]..':',
							usage 	= L["<Item Link>"],
							get 	= false,
							set 	= function(info, v) addon:Rem(v) end,
						},
					}
				}
			}
		}
	end
end
