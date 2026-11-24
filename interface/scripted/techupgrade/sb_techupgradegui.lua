require("/scripts/sb_assetmissing.lua")
local originalInit = init or function() end
local originalSetSelectedTech = setSelectedTech or function() end
local originalAnimateSelection = animateSelection or function() end
local originalPopulateTechList = populateTechList or function() end
local originalEquipTech = equipTech or function() end
local originalCreateTooltip = createTooltip or function() end
local originalTechSlotGroup = techSlotGroup or function() end
local originalUpdate = update or function() end
local originalPat_remove = pat_remove or function() end
local originalPat_techloadout = pat_techloadout or function(...) end

function init()
  sb_selectTechDescription = config.getParameter("sb_selectTechDescription")
  originalInit()

  if sb_didInit then return end --prevent stack overflow when removing techs with Patman's mod
  sb_didInit = true

  sb_techType()
  player.sb_equippedTech = player.equippedTech
  player.equippedTech = function(tech)
    if tech == "sb_suit" then return nil end
    return player.sb_equippedTech(tech)
  end

  --tech loadout fix, for swapping loadouts when viewing suit tech menu
  pat_techloadout = function(...)
    if self.selectedSlot == "sb_suit" then
      setSelectedSlot("Head")
      updateEquippedIcons()
      originalPopulateTechList("Head")
    end
    return originalPat_techloadout(...)
  end


  if pat_unequip then widget.setVisible("pat_unequip", false) end --no need for a tech button that doesnt do suits when we provide one that does
  player.sb_enabledTechs = player.enabledTechs
  player.sb_enableTech = player.enableTech

  player.enabledTechs = function() return self.selectedSlot ~= "sb_suit" and player.sb_enabledTechs() or sb_enabledSuitTechs end
  player.enableTech = function(tech)
    if self.selectedSlot ~= "sb_suit" then
      player.sb_enableTech(tech)
    else
      if #sb_enabledSuitTechs == 0 then
        sb_enabledSuitTechs = {tech}
      else
        sb_enabledSuitTechs[#sb_enabledSuitTechs+1] = tech
        table.sort(sb_enabledSuitTechs, function(a,b) return a<b end)
      end
      world.sendEntityMessage(player.id(), "sb_suitTech:equip", tech)
      sb_suit = tech
      sb_toggleButtons()
      populateTechList("sb_suit")
      world.sendEntityMessage(player.id(), "sb_suitTech:enable", tech)
--      player.setProperty("sb_enabledSuitTechs", sb_enabledSuitTechs)
    end
  end

  local pos = widget.getPosition("imgSelectedLegs")
  widget.setPosition("sb_btnSuit",{pos[1]+10, pos[2]-16})
--widget.setPosition("sb_btnSuit",{widget.getPosition("lblSlot")[1]-2, widget.getPosition("close")[2]-16})
--widget.setPosition("sb_btnSuit",{pos[1] - (widget.getChildAt({321, 236}) and 72 or 90),pos[2]-2}) --width of button plus 18/36
  sb_prepareSuits()
  sb_downloadTechDescription = config.getParameter("sb_downloadTechDescription")
  sb_bindTechDescription = config.getParameter("sb_bindTechDescription")
  sb_downloadCost = config.getParameter("sb_downloadCost", 1)
  sb_suitImage = string.format(config.getParameter("suitImagePath"), player.species(), player.gender())
  sb_suitSelectedPath = string.format(self.suitSelectedPath, player.species(), player.gender(), ""):gsub("-.png","")..".png"
  sb_suitImageColor = ""
  sb_suit = player.getProperty("sb_equippedSuitTech")
  sb_tooltip = root.assetJson("/interface/tooltips/sb_tech.tooltip") --TODO: use the one used for suit techs in the inventory tech display
  sb_tooltip.priceLabel.visible = false; sb_tooltip.moneyIcon.visible = false; sb_tooltip.background.fileHeader = "/interface/tooltips/sb_header4.png"
  sb_updateSuitImage()
end

--Literally only here because of bk3k's mods not hooking into anything other than init
--Can't have update replace itself with originalUpdate because that causes issues. vanillaUpdate > moddedUpdate > inABetaboundTrenchCoat!vanillaUpdate
function update(dt)
  sb_hooked = true
  originalUpdate(dt)
end

function setSelectedTech(techName)
  if self.selectedSlot ~= "sb_suit" then
    originalSetSelectedTech(techName)
    if sb_selectTechDescription then
      widget.setText("lblDescription", sb_selectTechDescription)
    end
  else
    self.selectedTech = techName
    if contains(sb_enabledSuitTechs, techName) then
      widget.setButtonEnabled("btnEnable", false)
      world.sendEntityMessage(player.id(), "sb_suitTech:equip", techName)
      sb_suit = techName --set it here in case the message arrives late
      sb_updateSuitImage()
    else
      widget.setButtonEnabled("btnEnable", false)
    end
  end
  sb_toggleButtons()
end

function animateSelection(dt)
  if self.selectedSlot ~= "sb_suit" then originalAnimateSelection(dt) else
    self.animationTimer = self.animationTimer + dt
    while self.animationTimer > self.selectionPulse do
      self.animationTimer = self.animationTimer - self.selectionPulse
    end

    widget.setVisible("imgSelectedHead", false)
    widget.setVisible("imgSelectedBody", false)
    widget.setVisible("imgSelectedLegs", false)
    widget.setImage("imgSelected", sb_suitSelectedPath..string.format("?multiply=FFFFFF%2x", math.floor(interp.sin((self.animationTimer / self.selectionPulse) * 2, 0, 1) * 255))..sb_suitImageColor)
  end
end

--Renaming this and only calling it in sb_showSuits works when bk3k is overriding, but since it overrides basically every function without hooking (including the function which actually equips the suit tech onto the player), that doesn't matter much. Yeah, we could change the callbacks for certain things in the config file, but why bend over backwards so much?
function populateTechList(slot)
  self.selectedTech = nil
  if slot ~= "sb_suit" then originalPopulateTechList(slot) else
    widget.clearListItems(self.techList)
    local listedTechs = {}
    for i = 1, 2 do
      local currentList = i == 1 and sb_enabledSuitTechs or sb_availableSuitTechs
      for suit = 1, #currentList do
        local tech = currentList[suit]
        player.makeTechUnavailable(tech)
        if root.hasTech(tech) and not contains(listedTechs, tech) then
          listedTechs[#listedTechs+1] = tech
          if not self.techs[tech] then self.techs[tech] = root.techConfig(tech) end
          local config = self.techs[tech]
          --Some mod setups can cause techs to end up in the wrong place... somehow. Check for it.
          if root.techType(tech) == "Suit" then
            local listItem = widget.addListItem(self.techList)
            widget.setText(string.format("%s.%s.techName", self.techList, listItem), config.shortDescription)
            widget.setData(string.format("%s.%s", self.techList, listItem), tech)
            widget.setImage(string.format("%s.%s.techIcon", self.techList, listItem), i == 1 and config.icon or self.techLockedIcon)

            if sb_suit == tech then
              widget.setListSelected(self.techList, listItem)
            end
          else
            --Not a suit tech, so remove it from the list
            local newOwned, newAvailable = {}, {}
            for i = 1, #sb_enabledSuitTechs do
              if tech ~= sb_enabledSuitTechs[i] then
                newOwned[#newOwned+1] = sb_enabledSuitTechs[i]
              end
            end
            for i = 1, #sb_availableSuitTechs do
              if tech ~= sb_availableSuitTechs[i] then
                newAvailable[#newAvailable+1] = sb_availableSuitTechs[i]
              end
            end
            player.setProperty("sb_enabledSuitTechs", newOwned)
            player.setProperty("sb_availableSuitTechs", newAvailable)
            player.makeTechAvailable(tech)
            player.sb_enableTech(tech)
            sb_prepareSuits()
          end
        end
      end
    end
  end
end

--function techCost(techName) --fixes being able to purchase non-suit techs as suits. doesnt fix it with bk3k but oh well
--  local cost = sb_techCost(techName)
--  return cost == 0 and self.selectedSlot == "sb_suit" and 1 or cost
--end

function techSlotGroup(button, slot)
  originalTechSlotGroup(button, slot)
  sb_toggleButtons()
end

function equipTech(tech)
  if self.selectedSlot ~= "sb_suit" then originalEquipTech(tech) end
end

function sb_unequip()
  local unequipped
  if self.selectedSlot == "sb_suit" then
    world.sendEntityMessage(player.id(), "sb_suitTech:equip")
    unequipped = sb_suit
    sb_suit = nil
  else
    local tech = player.equippedTech(self.selectedSlot)
    if tech then player.unequipTech(tech) end
    unequipped = tech
  end
  local selection = widget.getListSelected(self.techList)
  if unequipped and unequipped == widget.getData(self.techList .. "." .. selection) then
    --deselect unequipped tech
    populateTechList(self.selectedSlot)
  end
  updateEquippedIcons()
  sb_updateSuitImage()
  sb_toggleButtons()
end

function sb_showSuits()
  if sb_hooked then
    self.selectedSlot = "sb_suit"
    --manually toggle previous slot's radio button
    widget.setChecked("techSlotGroup." .. widget.getSelectedOption("techSlotGroup"), false)
    sb_updateSuitImage()
    populateTechList("sb_suit")
    widget.setText("lblDescription", sb_selectTechDescription)
    widget.setText("lblSlot", self.slotLabelText["sb_suit"])
    sb_toggleButtons()
  else
    player.interact("showPopup", config.getParameter("sb_modIncompatibilityPopup"))

    local scripts = root.assetJson("/interface/scripted/techupgrade/techupgradegui.config:scripts")
    if sb_checkClient() == "OpenSB" then
      for i = 1, #scripts do
        sb.logInfo(string.format('"%s" added by "%s"', scripts[i], root.assetOrigin(scripts[i])))
      end
    else
      sb.logInfo(sb.print(scripts, 2))
    end
  end
end

function sb_download()
  if self.selectedTech and (contains(sb_enabledSuitTechs, self.selectedTech) or contains(player.enabledTechs(), self.selectedTech)) then
    if player.isAdmin() or player.consumeItem({name="techcard",count=sb_downloadCost}) then
      player.giveItem({"sb_tech",1,{techModule=self.selectedTech}})
    else
      --TODO: play sfx
    end
  end
end

function sb_bind()
  if self.selectedTech and (contains(sb_enabledSuitTechs, self.selectedTech) or contains(player.enabledTechs(), self.selectedTech)) then
    if player.isAdmin() or player.consumeItem({name="techcard",count=sb_downloadCost}) then
      if not sb_bindedTechItemDescription then
        local itemConfig = root.itemConfig("sb_bindedtech").config
        sb_bindedTechItemDescription = itemConfig.descriptionTemplate
        sb_bindedTechItemSubtitle = itemConfig.subtitle
        sb_bindedTechItemDurabilityHit = itemConfig.durabilityHit
      end
      local description = string.format(sb_bindedTechItemDescription, self.techs[self.selectedTech].shortDescription)
      player.giveItem({"sb_bindedtech",1,{
        techModule = self.selectedTech,
        inventoryIcon = sb_assetmissing(self.techs[self.selectedTech].icon),
        description = "^clear;" .. string.gsub(string.gsub(description, "(%^.-%;)", ""),("\n"),""),
        durabilityHit = sb_bindedTechItemDurabilityHit,
        tooltipFields = {
          subtitle = string.format(sb_bindedTechItemSubtitle, root.techType(self.selectedTech)),
          fakeDescriptionLabel = description
        }
      }})
    else
      --TODO: play sfx
    end
  end
end

function sb_updateSuitImage()
  if sb_suit and root.hasTech(sb_suit) then
    sb_toggleButtons()
    self.animationTimer = 0
    sb_suitImageColor = root.techConfig(sb_suit).sb_suitImage or "?replace;73daff=f7d700;27abff=e99400;117ee4=c65d00;1f45d4=8a2400;002b72=430000;001522=230000?saturation=-50"
    widget.setImage("imgSuit", string.format(sb_suitImage)..string.format(sb_suitImageColor.."?multiply=FFFFFF%2x", math.floor(0.8 * 255)))
  else
    widget.setImage("imgSuit", string.format(self.suitImagePath, player.species(), player.gender()))
  end
end

function pat_remove()
  if self.selectedSlot ~= "sb_suit" then
    sb_toggleButtons()
    return originalPat_remove()
  end
end

function sb_toggleButtons()
  local equipped = self.selectedSlot ~= "sb_suit" and player.equippedTech(self.selectedSlot) or self.selectedSlot == "sb_suit" and sb_suit
  widget.setButtonEnabled("sb_unequip", equipped)

  local unlocked = self.selectedTech and contains(player.enabledTechs(), self.selectedTech)
  widget.setButtonEnabled("sb_download", unlocked)
  widget.setButtonEnabled("sb_bind", unlocked)
end

function sb_prepareSuits()
  sb_enabledSuitTechs, sb_availableSuitTechs = player.getProperty("sb_enabledSuitTechs", {}), player.getProperty("sb_availableSuitTechs", {})
  if #sb_enabledSuitTechs > 1 then table.sort(sb_enabledSuitTechs, function(a, b) return a < b end) end
  if #sb_availableSuitTechs > 1 then table.sort(sb_availableSuitTechs, function(a, b) return a < b end) end
  widget.setButtonEnabled("sb_btnSuit", #sb_enabledSuitTechs + #sb_availableSuitTechs > 0)

--This prevents the suit list from erroring if bk3k's techhelper script is installed, but it's actually better to let it error so we can find out which mod has the damned thing. Fixing it here doesn't fix the issue, it just exposes ANOTHER one that bk3k causes but without a traceback

--local function loadTechConfig(techs)
--  for i = 1, #techs do
--    if root.hasTech(techs[i]) and not self.techs[techs[i]] then
--      self.techs[techs[i]] = root.techConfig(techs[i])
--    end
--  end
--end
--
--loadTechConfig(sb_enabledSuitTechs)
--loadTechConfig(sb_availableSuitTechs)
end

function createTooltip(p)
  local name = widget.getChildAt(p)

  if name then
    if name == ".sb_download" then
      return sb_downloadTechDescription
    elseif name == ".sb_bind" then
      return sb_bindTechDescription
    end

    name = name and name:sub(2, (name:find("%.", 26) or 3) - 1) or nil
    name = name and widget.getData(name)
    if name then
      sb_tooltip.descriptionLabel.value = self.techs[name].description .. " " .. (self.techs[name].sb_longDescription or "")
      return sb_tooltip
    end
  end

  return originalCreateTooltip(p)
end