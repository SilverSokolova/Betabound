function init()
  local techConfig = root.techConfig(config.getParameter("tech"))

  depletionTime = techConfig["depletionTime"]
  rechargeTime = techConfig["rechargeTime"]

  minimumSubmersion = root.assetJson("/player.config:statusControllerSettings.minimumLiquidStatusEffectPercentage")
  statGroup = effect.addStatModifierGroup({})
end

function update(dt)
  local lavaImmunity = status.resourcePercentage("sb_lavaImmunity")

  local validLiquid = mcontroller.liquidId() == 2
  local submerged = mcontroller.liquidPercentage() >= minimumSubmersion
  status.setResourcePercentage("sb_lavaImmunity", lavaImmunity + ((dt / ((validLiquid and submerged and depletionTime or rechargeTime))) * (validLiquid and -1 or 1)))

  effect.setStatModifierGroup(statGroup, {
    {stat = "lavaImmunity", amount = lavaImmunity == 0 and 0 or 1}
  })
end

function uninit()
  status.setResourcePercentage("sb_lavaImmunity", 0)
end
