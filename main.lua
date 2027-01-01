local api = require("api")
--local settings = api.GetSettings("raidstats")

-- First up is the addon definition!
-- This information is shown in the Addon Manager.
-- You also specify "unload" which is the function called when unloading your addon.
local ep_addon = {
  name = "Raid Stats",
  author = "Delarme",
  desc = "Shows top raid stats",
  version = "0.6.3"
}

local debug = false

local CLASS_BATTLERAGE = 1
local CLASS_WITCHCRAFT = 2
local CLASS_DEFENSE = 3
local CLASS_AURAMANCY = 4
local CLASS_OCCULTISM = 5
local CLASS_ARCHER = 6
local CLASS_MAGE = 7
local CLASS_SHADOWPLAY = 8
local CLASS_SONGCRAFT = 9
local CLASS_VITALISM = 10

local advStatsWnd
local raidStatsWnd

local height = 20
local heightoffset = 30

local labels = {
  "Melee Attack",
  "Ranged Attack",
  "Magic Attack",
  "Healing Power",
  "Melee Health",
  "Ranged Health",
  "Magic Health",
  "Ode"
}

local advStatsWndo
local BuffModificationFunctions = require("raidstats/buffs")
local DebuffModificationFunctions = require("raidstats/debuffs")
local cache = {}
local cachemodified = false
local settings
local ROWPADDING = 7

local function Sub(tablea, tableb)
  local outtable = {}
  for key,_ in pairs(tablea) do
	if tableb[key] ~= nil then
	  outtable[key] = tablea[key] - tableb[key]
	end
  end
  return outtable
end

function table_equal(t1, t2)
  if type(t1) ~= "table" or type(t2) ~= "table" then
	return false
  end
  for k, v in pairs(t1) do
	if type(v) == "table" and type(t2[k]) == "table" then
	  if not table_equal(v, t2[k]) then 
		return false 
	  end
	elseif v ~= t2[k] then
	  return false
	end
  end
  return true
end

local function GetBuffs(unit)
  local buffCount = api.Unit:UnitBuffCount(unit)
  local bufftable = {}
  for i = 0, buffCount do
	local buff = api.Unit:UnitBuff(unit, i)
	if buff ~= nil then
	  bufftable[buff.buff_id] = buff
	  buff.data = api.Ability:GetBuffTooltip(buff.buff_id, 1)
	end
  end
end

local function ComputeEffectiveStat(dps, critrate, critbonus, statbonus, acc)
  local critrateper = critrate / 100
  local critbonusper = critbonus / 100
  local statbonus = 1 + (statbonus / 100)
  local accper = acc / 100
  return dps * ( 1 + (critrateper * critbonusper)) * statbonus * accper
end

local function GetUnitId(unit)
  return api.Unit:GetUnitId(unit)
end

local function GetUnitNameById(unitid)
  return api.Unit:GetUnitNameById(unitid)
end


local function GetData(unit)
  local charInfoStat = api.Unit:UnitInfo(unit)
  local unitid = api.Unit:GetUnitId(unit)

  if charInfoStat == 0 then
	if settings.enablecache then
	  local gotunitname, unitname = pcall(GetUnitNameById, unitid)
	  if gotunitname then
		if cache[unitname] ~= nil then
		  return cache[unitname], true
		end
	  end
	end
  end

  local unitinfo = api.Unit:GetUnitInfoById(unitid)
  local maxhp = unitinfo.max_hp
	
  local hassongcraft = false
  local hasbattlerage = false
  local hasshadowplay = false

  for i = 1, 3 do
	if unitinfo.class[tostring(i)] == CLASS_SONGCRAFT then
	  hassongcraft = true
	end
	if unitinfo.class[tostring(i)] == CLASS_BATTLERAGE then
	  hasbattlerage = true
	end
	if unitinfo.class[tostring(i)] == CLASS_SHADOWPLAY then
	  hasshadowplay = true
	end
  end

  local buffCount = api.Unit:UnitBuffCount(unit) or 0
  local debuffCount = api.Unit:UnitDeBuffCount(unit) or 0

  local stat = {}
  stat.maxhp = maxhp

  stat.haszeal = false
  stat.hasode = false
  stat.odelevel = 0

  if (hassongcraft) then
	stat.odelevel = 3
  end

  stat.rhythmstacks = 0
  stat.deliriumstacks = 0
  stat.hasbattlefocus = false
  stat.hasfrenzy = false
  stat.increaseallattacksstacks = 0
  stat.decreasesdefensestacks = 0

  stat.greyhonorpot = false
  stat.pinkhonorpot = false
  stat.hasseaknight = false
  stat.grandperformance = false
  stat.skilldmgbuff = 0

  stat.healdpsmod = 0
  stat.spelldpsmod = 0
  stat.meleedpsmod = 0
  stat.rangeddpsmod = 0
  stat.skilldmgbuff = 0
  stat.magicdefensemod = 0
  stat.physdefensemod = 0

  stat.heal_dps					  = charInfoStat.heal_dps
  stat.heal_critical_rate		  = charInfoStat.heal_critical_rate
  stat.heal_critical_bonus		  = charInfoStat.heal_critical_bonus
  stat.heal_mul					  = charInfoStat.heal_mul

  stat.melee_dps				  = charInfoStat.melee_dps
  stat.melee_critical_rate		  = charInfoStat.melee_critical_rate
  stat.melee_critical_bonus		  = charInfoStat.melee_critical_bonus
  stat.melee_damage_mul			  = charInfoStat.melee_damage_mul
  stat.melee_success_rate		  = charInfoStat.melee_success_rate

  stat.ranged_dps				  = charInfoStat.ranged_dps
  stat.ranged_critical_rate		  = charInfoStat.ranged_critical_rate
  stat.ranged_critical_bonus	  = charInfoStat.ranged_critical_bonus
  stat.ranged_damage_mul		  = charInfoStat.ranged_damage_mul
  stat.ranged_success_rate		  = charInfoStat.ranged_success_rate

  stat.spell_dps				  = charInfoStat.spell_dps
  stat.spell_critical_rate		  = charInfoStat.spell_critical_rate
  stat.spell_critical_bonus		  = charInfoStat.spell_critical_bonus
  stat.spell_damage_mul			  = charInfoStat.spell_damage_mul
  stat.spell_success_rate		  = charInfoStat.spell_success_rate

  stat.incoming_spell_damage_mul  = charInfoStat.incoming_spell_damage_mul
  stat.incoming_melee_damage_mul  = charInfoStat.incoming_melee_damage_mul 
  stat.incoming_ranged_damage_mul = charInfoStat.incoming_ranged_damage_mul 
  stat.magic_resist_percentage	  = charInfoStat.magic_resist_percentage
  stat.armor_percentage			  = charInfoStat.armor_percentage
  stat.battle_resist			  = charInfoStat.battle_resist

  if api.Equipment.GetEquippedAttunement ~= nil then
	local att = api.Equipment:GetEquippedAttunement(unit)
	if att ~= nil then
	  if att.name == "Life" then 
		stat.odelevel = stat.odelevel + 1
	  end
	end
  end

  local ode = 0
  if stat.odelevel == 3 then
	ode = ComputeEffectiveStat((stat.heal_dps * 0.375) + 72, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  elseif stat.odelevel == 4 then
	ode = ComputeEffectiveStat((stat.heal_dps * 0.525) + 104, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  elseif stat.odelevel == 5 then
	ode = ComputeEffectiveStat((stat.heal_dps * 0.7) + 132, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  end	

  local effectiveHealingPower = ComputeEffectiveStat(stat.heal_dps, stat.heal_critical_rate, stat.heal_critical_bonus, stat.heal_mul, 100)

  local effectivemeleeattack = ComputeEffectiveStat(stat.melee_dps, stat.melee_critical_rate, stat.melee_critical_bonus, stat.melee_damage_mul, stat.melee_success_rate)

  local effectiverangedattack = ComputeEffectiveStat(stat.ranged_dps, stat.ranged_critical_rate, stat.ranged_critical_bonus, stat.ranged_damage_mul, stat.ranged_success_rate)

  local effectivemagicattack = ComputeEffectiveStat(stat.spell_dps, stat.spell_critical_rate, stat.spell_critical_bonus, stat.spell_damage_mul, stat.spell_success_rate)

  local mmul = stat.incoming_spell_damage_mul
  if mmul > 99.95 then
	mmul = -99.95
  end
  local magicmul = 100 / (100 + mmul) 

  local pmul = stat.incoming_melee_damage_mul
  if pmul > 99.95 then
	pmul = -99.95
  end

  local meleemul = 100 / (100 + pmul ) 
  local rmul = stat.incoming_ranged_damage_mul
  if rmul > 99.95 then
	rmul = -99.95
  end
  local rangedmul = 100 / (100 + rmul )

  -- div 0 alert or worse ;3 Thanks Crawling!
  local mres = stat.magic_resist_percentage
  if (mres > 99.95) then
	mres = 99.95
  end
  local ares = stat.armor_percentage
  if (ares > 99.95) then
	ares = 99.95
  end

  local armorres = 100 / (100 - ares)
  local magicres = (100 / (100 - mres))
  local toughreduc = stat.battle_resist / (8000 + stat.battle_resist)
  local toughmul = (1 / (1 - toughreduc))

  local cmeleehp = stat.maxhp * armorres * toughmul * meleemul
  local crangedhp = stat.maxhp * armorres * toughmul * rangedmul
  local cmagichp = stat.maxhp * magicmul * magicres * toughmul 

  for i = 1, buffCount  do
	local buff = api.Unit:UnitBuff(unit, i)
	if (BuffModificationFunctions[buff.buff_id] ~= nil) then
	  BuffModificationFunctions[buff.buff_id](stat, buff)
	else
	  if debug then
		api.Log:Info(buff)
	  end
	end
  end

  for i = 1, debuffCount do
    local buff = api.Unit:UnitDeBuff(unit, i)
	if (DebuffModificationFunctions[buff.buff_id] ~= nil) then
	  DebuffModificationFunctions[buff.buff_id](stat, buff)
	else
	  if debug then
		api.Log:Info(buff)
	  end
	end
  end

  stat.melee_damage_mul = stat.melee_damage_mul - stat.skilldmgbuff
  stat.ranged_damage_mul = stat.ranged_damage_mul - stat.skilldmgbuff
  stat.spell_damage_mul = stat.spell_damage_mul - stat.skilldmgbuff

  if hasbattlerage then
	melee_critical_bonus = stat.melee_critical_bonus + (20 * (20 / 37.5)) --normalize battle focus
	stat.melee_damage_mul = stat.melee_damage_mul + (2 * (5 - stat.deliriumstacks))
	stat.melee_critical_bonus = stat.melee_critical_bonus + (5 * (5 - stat.deliriumstacks))
  end
	
  if hassongcraft then
	local zealgems = 0

	local gems = api.Equipment:GetEquippedSkillsetLunagems(unit)
	for i = 1, #gems do
	  if gems[i] == 38181 then
		zealgems = zealgems + 1
	  end
	end
	-- compute normalized zeal rate
	local zealuptime = 6 + (0.7 * zealgems)
	local critinc = (zealuptime / 12 ) * 5
	local bonusinc = (zealuptime / 12 ) * 75
	stat.heal_critical_rate = stat.heal_critical_rate + critinc
	stat.heal_critical_bonus = stat.heal_critical_bonus + bonusinc

	stat.melee_critical_rate = stat.melee_critical_rate + critinc
	stat.melee_critical_bonus = stat.melee_critical_bonus + bonusinc

	stat.ranged_critical_rate = stat.ranged_critical_rate + critinc
	stat.ranged_critical_bonus = stat.ranged_critical_bonus + bonusinc

	stat.spell_critical_rate = stat.spell_critical_rate  + critinc
	stat.spell_critical_bonus = stat.spell_critical_bonus + bonusinc

	-- IF RHYTHM LEARNED (assumed)
	stat.healdpsmod = stat.healdpsmod + (7 * (15 - stat.rhythmstacks))
	stat.spelldpsmod = stat.spelldpsmod + (7 * (15 - stat.rhythmstacks))
  end

  if stat.hasode == false then
	if stat.odelevel == 5 then
	  stat.healdpsmod = stat.healdpsmod + 130  
	elseif stat.odelevel == 4 then
	  stat.healdpsmod = stat.healdpsmod + 105
	else
	  stat.healdpsmod = stat.healdpsmod + 80
	end
  else
	if stat.grandperformance == true then
	  if stat.odelevel == 5 then  
		stat.healdpsmod = stat.healdpsmod - 169
		stat.healdpsmod = stat.healdpsmod + 130
	  elseif stat.odelevel == 4 then
		stat.healdpsmod = stat.healdpsmod - 136.5
		stat.healdpsmod = stat.healdpsmod + 105
	  else
		stat.healdpsmod = stat.healdpsmod - 104
		stat.healdpsmod = stat.healdpsmod + 80
	  end
	end
  end

  if stat.greyhonorpot then
	stat.heal_dps = stat.heal_dps + (stat.healdpsmod * 1.15)
	stat.spell_dps = stat.spell_dps + (stat.spelldpsmod * 1.15)
  else
	stat.heal_dps = stat.heal_dps + stat.healdpsmod
	stat.spell_dps = stat.spell_dps + stat.spelldpsmod
  end

  if stat.pinkhonorpot then
	stat.melee_dps = stat.melee_dps + (stat.meleedpsmod * 1.15)
	stat.ranged_dps = stat.ranged_dps + (stat.rangeddpsmod * 1.15)
  else
	stat.melee_dps = stat.melee_dps + stat.meleedpsmod
	stat.ranged_dps = stat.ranged_dps + stat.rangeddpsmod
  end
	
  local normalizedHealingPower = ComputeEffectiveStat(stat.heal_dps, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  local normalizedmeleeattack = ComputeEffectiveStat(stat.melee_dps, stat.melee_critical_rate, stat.melee_critical_bonus, stat.melee_damage_mul, stat.melee_success_rate)
  local normalizedrangedattack = ComputeEffectiveStat(stat.ranged_dps, stat.ranged_critical_rate, stat.ranged_critical_bonus, stat.ranged_damage_mul, stat.ranged_success_rate)
  local normalizedmagicattack = ComputeEffectiveStat(stat.spell_dps, stat.spell_critical_rate, stat.spell_critical_bonus, stat.spell_damage_mul, stat.spell_success_rate)

  mmul = stat.incoming_spell_damage_mul
  if mmul > 99.95 then
	mmul = 99.95
  end
  magicmul = 100 / (100 + mmul) 

  pmul = stat.incoming_melee_damage_mul
  if pmul > 99.95 then
	pmul = 99.95
  end

  meleemul = 100 / (100 + pmul ) 
  rmul = stat.incoming_ranged_damage_mul
  if rmul > 99.95 then
	rmul = 99.95
  end
  rangedmul = 100 / (100 + rmul )

	-- div 0 alert or worse ;3 Thanks Crawling!
  if (stat.magic_resist_percentage > 99.95) then
	stat.magic_resist_percentage = 99.95
  end
  if (stat.armor_percentage > 99.95) then
	stat.armor_percentage = 99.95
  end
  armorres = 100 / (100 - stat.armor_percentage)
  magicres = (100 / (100 - stat.magic_resist_percentage))
  toughreduc = stat.battle_resist / (8000 + stat.battle_resist)
  toughmul = (1 / (1 - toughreduc))

  local meleehp = stat.maxhp * armorres * toughmul * meleemul
  local rangedhp = stat.maxhp * armorres * toughmul * rangedmul
  local magichp = stat.maxhp * magicmul * magicres * toughmul 

  local data = {}
  data[1] = effectivemeleeattack
  data[2] = effectiverangedattack
  data[3] = effectivemagicattack
  data[4] = effectiveHealingPower
  data[5] = cmeleehp
  data[6] = crangedhp
  data[7] = cmagichp

  data[8] = normalizedmeleeattack
  data[9] = normalizedrangedattack
  data[10] = normalizedmagicattack
  data[11] = normalizedHealingPower
  data[12] = meleehp
  data[13] = rangedhp
  data[14] = magichp

  local normalizedode = 0

  if stat.odelevel == 3 then
	normalizedode = ComputeEffectiveStat((stat.heal_dps * 0.375) + 72, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  elseif stat.odelevel == 4 then
	normalizedode = ComputeEffectiveStat((stat.heal_dps * 0.525) + 104, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  elseif stat.odelevel == 5 then
	normalizedode = ComputeEffectiveStat((stat.heal_dps * 0.7) + 132, stat.heal_critical_rate, stat.heal_critical_bonus,  stat.heal_mul, 100)
  end
  data[15] = ode
  data[16] = normalizedode
  if settings.enablecache then
	local gotunitname, unitname = pcall(GetUnitNameById, unitid)
	if gotunitname then
	  if cache[unitname] == nil or not table_equal(cache[unitname], data) then
		cache[unitname] = data
		cachemodified = true
	  end
	end
  end
  return data, false
end



local myName = ""

local function Fetch(unit, type)
  local gotunitid, unitid = pcall(GetUnitId, unit)

  if gotunitid == false then
	return false, "no unit id"
  end
  if unitid == nil then
	return false, "unit id is nil"
  end
	
  local gotunitname, unitname = pcall(GetUnitNameById, unitid)
  if gotunitname == false then
	return false, unitname
  end
  if unitname == nil then
	return false, "could not get unit name"
  end
  if unit ~= "player" then
	if unitname == myName then
	  return false, "self, skipping"
	end
  end
  local success, statdata, cached = pcall(GetData, unit)
  if success == false then
	--api.Log:Info(statdata)
	return false
  end
  return true, {["name"] = unitname, ["data"] = statdata[type]}
end

local function GetRaidData(type)
  out = {}

  local res, myself = Fetch("player", type)
  if res ~= false then
	myName = myself.name
	out[myself.name] = myself.data
  end

  for i = 1, 50 do
	local unit = "team" .. i
		
	local result, output = Fetch(unit, type)
	if result ~= false then
	  --api.Log:Info(unit .. " " .. output.name)
	  out[output.name] = output.data
	else
	  --api.Log:Info(output)
	end
  end
  return out
end
local function GetDefaults()
  local defaultsettings = {}

  defaultsettings.posx = 0
  defaultsettings.posy = -100
  defaultsettings.anchor = "RIGHT"

  defaultsettings.filter = 1
  defaultsettings.type = 1

  defaultsettings.visible = false
  defaultsettings.enablecache = true
  defaultsettings.autoquery = false
  return defaultsettings
end
local function LoadCache()
  local file = "raidstats\\.data\\cache.lua"
  return api.File:Read(file)
end
local function LoadFile()
  local file = "raidstats\\.data\\_global.lua"
  return api.File:Read(file)
end

local function LoadData()
  local loaded, loadedcache = pcall(LoadCache)
  if loaded == true then
	if loadedcache ~= nil then
	  cache = loadedcache
	end
  end

  local res, settingsdata = pcall(LoadFile)
  if res == true then
	if settingsdata ~= nil then
	  if settingsdata.visible == nil then
		settingsdata.visible = false
	  end
	  if settingsdata.enablecache == nil then
		settingsdata.enablecache = true
	  end
	  if settingsdata.autoquery == nil then
		settingsdata.autoquery = false
	  end
	end
	return settingsdata
  end

  return nil
end

local function TryLoadOrDefaults()
  local data = LoadData()
  if data == nil then
	data = GetDefaults()
  end

  return data
end

local function SaveData(settings)
	api.File:Write("raidstats\\.data\\_global.lua", settings)
	if cachemodified then
	  api.File:Write("raidstats\\.data\\cache.lua", cache)
	  cachemodified = false
	end
end

local function SavePosition(wnd)
  local posx, posy = wnd:GetOffset()
  settings.anchor = "TOPLEFT"
  settings.posx = posx
  settings.posy = posy
  SaveData(settings)
end

local function OnTypeChanged(newType)
  settings.type = newType
  SaveData(settings)
end

local function OnFilterChanged(newFilter)
  settings.filter = newFilter
  SaveData(settings)
end

local function OnMinimizedChanged(visible)
  settings.visible = visible
  SaveData(settings)
end
local first = false

local iterator = 0
local delayctr = 10

local function RunFirstUpdate()
  if first then
	return
  end
  first = true

  raidStatsWnd:ApplySettings(settings)
  raidStatsWnd.OnMinimizedChanged = OnMinimizedChanged
  --raidStatsWnd:ReleaseHandler("OnUpdate")

end

local function OnUpdate(wnd)
  RunFirstUpdate()
  if settings.autoquery then 
	delayctr = delayctr - 1
	if delayctr > 0 then
	  return
	end
	delayctr = 30

	iterator = iterator + 1
	if iterator > 50 then
	  iterator = 1
	end

	local unit = "team" .. tostring(iterator)

	if settings.enablecache then
	  GetData(unit)
	end
  end


end

local function AddCheckButtonToWindow(wnd, buttonlabelname, buttonlabel, buttonname, parent, anchor, x, y)
  local Label = wnd:CreateChildWidget("label", buttonlabel, 0, true)
  if parent ~= nil then
	Label:AddAnchor("BOTTOMLEFT", parent, 0, (FONT_SIZE.LARGE + ROWPADDING))
  else
	Label:AddAnchor(anchor, wnd, x, y)
  end
  Label:SetText(buttonlabelname)
  Label:SetHeight(FONT_SIZE.LARGE)
  Label.style:SetFontSize(FONT_SIZE.LARGE)
  Label.style:SetAlign(3)
  ApplyTextColor(Label, FONT_COLOR.DEFAULT)

  wnd[buttonlabel] = Label

  wnd[buttonname] = api._Library.UI.CreateCheckButton("shiftCheckButton", wnd, nil)
  wnd[buttonname]:AddAnchor("RIGHT", Label, 150, 0)
  wnd[buttonname]:SetButtonStyle("default")
  wnd[buttonname]:Show(true)   

end


local settingswindow
local function CreateViewOfSettingsFrame()
  local w = api.Interface:CreateWindow("RaidStatsSettingsWnd", "Raid Stats Settings", 600, 200)
  w:SetTitle("Settings")
  w:AddAnchor("CENTER", "UIParent", 0, 0)
  w:SetCloseOnEscape(true)

  local saveButton = w:CreateChildWidget("button", "saveButton", 0, false)
  saveButton:SetText("Save")
  saveButton:AddAnchor("BOTTOM", w, -45, -10)
  ApplyButtonSkin(saveButton, BUTTON_BASIC.DEFAULT)

  w.saveButton = saveButton


  w:Show(false)
  function w:OnClose()
    w:Show(false)
    SaveData(settings)
  end
   w.saveButton:SetHandler("OnClick", w.OnClose)

  if api._Library == nil then
	api.Log:Err("Addon Library Missing. Install the Addon Library to use Raid Stats")
	return w
  end
  AddCheckButtonToWindow(w, "Enable Cache:", "EnableCacheLabel", "EnableCacheButton", nil, "TOPLEFT", 15, 30)
  AddCheckButtonToWindow(w, "Enable Autoquery:", "EnableAutoQueryLabel", "EnableAutoQueryButton", w.EnableCacheLabel)

  function w:CacheOnCheckChanged()
    local checked = w.EnableCacheButton:GetChecked()
    settings.enablecache = checked
	--clear cache if unchecked
	if settings.enablecache == false then
	  cache = {}
	  cachemodified = true
	end
    SaveData(settings)
  end

  function w:AutoQueryOnCheckChanged()
    local checked = w.EnableAutoQueryButton:GetChecked()
    settings.autoquery = checked
    SaveSettings(settings)
  end
  
  w.EnableCacheButton:SetChecked(settings.enablecache)
  w.EnableAutoQueryButton:SetChecked(settings.autoquery)
  
  w.EnableCacheButton:SetHandler("OnCheckChanged", w.CacheOnCheckChanged)
  w.EnableAutoQueryButton:SetHandler("OnCheckChanged", w.AutoQueryOnCheckChanged)

  return w
end


local function OnSettingToggle()
  settingswindow:Show(not settingswindow.Visible)
end

local function ProtectedLoad()
  info = ADDON:GetContent(UIC.CHARACTER_INFO)

  settings = TryLoadOrDefaults()
  local suc, wnd = pcall(require, "raidstats/stats_raid_view")
  if suc then
	raidStatsWnd = wnd
  else
	api.Log:Err(wnd)
  end

  raidStatsWnd:SetGetDataDelegate(GetRaidData)

  raidStatsWnd:SetOnMoveDelegate(SavePosition)
  raidStatsWnd.OnTypeChanged = OnTypeChanged
  raidStatsWnd.OnFilterChanged = OnFilterChanged
  

  raidStatsWnd:SetHandler("OnUpdate", OnUpdate)

  data = GetData("player")

  advStatsWndo = api.Interface:CreateWindow("advStatsWndo", "Effective Stats", 300, 200)
  advStatsWndo.child = {}
  advStatsWndo:Show(false)
	
  for i = 1, 7 do 
	k = i + 7
	advStatsWndo.child[i] = api.Interface:CreateWidget("label", "text" .. i, advStatsWndo)
	advStatsWndo.child[i]:AddAnchor("TOPLEFT", 12, height * i +heightoffset)
	advStatsWndo.child[i]:SetExtent(255, height)
	advStatsWndo.child[i]:SetText(labels[i])
	advStatsWndo.child[i].style:SetColor(0, 0, 0, 1)
	advStatsWndo.child[i].style:SetAlign(ALIGN.LEFT)
	advStatsWndo.child[i]:Show(true)

	advStatsWndo.child[k] = api.Interface:CreateWidget("label", "textstat" .. i, advStatsWndo)
	advStatsWndo.child[k]:AddAnchor("TOPLEFT", 200, height * i +heightoffset)
	advStatsWndo.child[k]:SetExtent(255, height)
	advStatsWndo.child[k]:SetText(string.format("%.0f", data[i]))
	advStatsWndo.child[k].style:SetColor(0, 0, 0, 1)
	advStatsWndo.child[k].style:SetAlign(ALIGN.LEFT)
	advStatsWndo.child[k]:Show(true)
  end
  local suc, sw = pcall(CreateViewOfSettingsFrame)
  if suc then
	settingswindow = sw
  else
	api.Log:Info("Failed To Load Settings Window")
	api.Log:Err(sw)
  end
end

-- The Load Function is called as soon as the game loads its UI. Use it to initialize anything you need!
local function Load() 
  local suc, ret = pcall(ProtectedLoad)

end

-- Unload is called when addons are reloaded.
-- Here you want to destroy your windows and do other tasks you find useful.
local function Unload()
  if advStatsWndo ~= nil then
	advStatsWndo:Show(false)
	advStatsWndo = nil
  end
  if raidStatsWnd ~= nil then
	raidStatsWnd:Close()
	raidStatsWnd = nil
  end
  if settingswindow ~= nil then
	settingswindow:Show(false)
	settingswindow = nil
  end
end

if api._Addons == nil then
  api._Addons = {}
end
local advstatsapi = {}
advstatsapi.GetData = GetData
api._Addons.AdvStats = advstatsapi

-- Here we make sure to bind the functions we defined to our addon. This is how the game knows what function to use!
ep_addon.OnLoad = Load
ep_addon.OnUnload = Unload
ep_addon.OnSettingToggle = OnSettingToggle

return ep_addon