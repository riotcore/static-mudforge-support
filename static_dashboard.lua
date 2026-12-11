plugin = {
  id = "static-dashboard",
  name = "Static Overview",
  version = "1.0.2",
  description = "Your character, Morph, professions, conditions, combat and quests in one optional view."
}

-- A read-only projection of existing GMCP. Never save character data locally.
local widget = nil
local characterId = nil
local state = {}
local activityReceived = false
local activityTimer = false
local activitySubscribed = false
local keys = {
  character = "State.Character.V1",
  progression = "State.Progression.V1",
  physiology = "State.Physiology.V1",
  combat = "State.Combat.V1",
  inventory = "State.Inventory.V1",
  quests = "State.Quests.V1",
  skills = "State.Skills.V1",
  activity = "State.Activity.V1"
}

local function tableOrEmpty(value)
  return type(value) == "table" and value or {}
end

local function bridgeList(value)
  local out = {}
  if type(value) ~= "table" then return out end
  local i = 0
  while true do
    local item = value[i] or value[tostring(i)]
    if item == nil then break end
    table.insert(out, item)
    i = i + 1
  end
  if #out > 0 then return out end
  i = 1
  while true do
    local item = value[i] or value[tostring(i)]
    if item == nil then break end
    table.insert(out, item)
    i = i + 1
  end
  return out
end

local function str(value, fallback)
  if type(value) == "string" and value ~= "" then return value end
  if type(value) == "number" then return tostring(value) end
  return fallback or "—"
end

local function escape(value)
  local s = str(value, "")
  s = string.gsub(s, "&", "&amp;")
  s = string.gsub(s, "<", "&lt;")
  s = string.gsub(s, ">", "&gt;")
  s = string.gsub(s, '"', "&quot;")
  return s
end

local function minutes(seconds)
  local n = tonumber(seconds)
  if n == nil or n <= 0 then return "0m" end
  return tostring(math.ceil(n / 60)) .. "m"
end

local function reset()
  if activityTimer then killTimer(activityTimer) end
  activityTimer = false
  activityReceived = false
  activitySubscribed = false
  characterId = nil
  state = {}
end

-- Only the server changes activity identity, deadlines, phase or completion.
-- This local animation never sends a command or advances game state.
local function activityRemaining(item)
  local left = tonumber(item.remaining_ms) or 0
  if item.paused == true then return left end
  local elapsed = activityReceived and math.max(0, getCurrentTime() - activityReceived) or 0
  return math.max(0, left - elapsed)
end
local function activitySeconds(item)
  return math.ceil(activityRemaining(item) / 1000)
end

local function summary()
  if characterId == nil then return "Waiting for Static character data." end
  local c = tableOrEmpty(state.character)
  local p = tableOrEmpty(state.progression)
  local ph = tableOrEmpty(state.physiology)
  local co = tableOrEmpty(state.combat)
  local inv = tableOrEmpty(state.inventory)
  local quests = tableOrEmpty(state.quests)
  local lines = {}
  local function add(line) lines[#lines + 1] = line end
  add(str(c.name) .. " · Level " .. str(c.level, "?") .. " · Rewarps " .. str(c.rewarps, "0"))
  local form = str(c.form, "human")
  local timer = tonumber(c.morph_active_seconds) or 0
  local cooldown = tonumber(c.morph_cooldown_seconds) or 0
  add("Morph: " .. form .. (timer > 0 and (" · " .. minutes(timer) .. " remaining") or "")
    .. (cooldown > 0 and (" · " .. minutes(cooldown) .. " cooldown") or ""))
  add("Grit: " .. str(p.grit_pool, "—") .. " · Profession work: "
    .. (p.profession_work_allowed == false and "unavailable in this form"
      or p.profession_work_allowed == true and "available" or "pending"))
  local careers = bridgeList(p.professions)
  if #careers > 0 then
    add("Professions:")
    for _, item in ipairs(careers) do
      if type(item) == "table" then
        local nextStep = tableOrEmpty(item.next_technique)
        local extra = nextStep.label and (" · next: " .. str(nextStep.label)) or ""
        add("  " .. str(item.key) .. " " .. str(item.natural_mastery, "0")
          .. " natural / " .. str(item.effective_mastery, "0") .. " effective" .. extra)
      end
    end
  end
  local effects = bridgeList(ph.effects)
  if #effects > 0 then
    local names = {}
    for _, item in ipairs(effects) do
      if type(item) == "table" then
        names[#names + 1] = str(item.kind) .. (item.body_part and (" (" .. str(item.body_part) .. ")") or "")
      end
    end
    if #names > 0 then add("Conditions: " .. table.concat(names, ", ")) end
  else
    add(state.physiology and "Conditions: none reported" or "Conditions: pending")
  end
  if co.active == true then
    add("Combat: active · action in " .. str(co.ready_in_ticks, "?") .. " ticks")
  else
    add(state.combat and "Combat: idle" or "Combat: pending")
  end
  if inv.total ~= nil then add("Belongings: " .. str(inv.total, "0") .. " originals (collection may be paged)") end
  local q = bridgeList(quests.quests)
  local active = {}
  for _, item in ipairs(q) do
    if type(item) == "table" and (item.status == "active" or item.status == "accepted") then
      active[#active + 1] = str(item.title)
    end
  end
  if #active > 0 then add("Quests on received page: " .. table.concat(active, ", ")) end
  if quests.total ~= nil then add("Quest history: " .. str(quests.total, "0") .. " (paged)") end
  local activities = tableOrEmpty(state.activity)
  for _, item in ipairs(bridgeList(activities.activities)) do
    if type(item) == "table" then
      add(str(item.label) .. " · " .. str(item.phase) .. ": " .. tostring(activitySeconds(item)) .. " seconds remaining")
    end
  end
  for _, item in ipairs(bridgeList(activities.plots)) do
    if type(item) == "table" then
      add("Plot " .. str(item.id) .. " · " .. str(item.label) .. ": "
        .. (item.phase == "growing" and (tostring(activitySeconds(item)) .. " seconds remaining") or str(item.phase)))
    end
  end
  add("Map: native MudForge mapper + Static Map Intel · Stocks: sstocks")
  return table.concat(lines, "\n")
end

local function render()
  if widget == nil then return end
  local lines = {}
  for line in string.gmatch(summary() .. "\n", "(.-)\n") do
    lines[#lines + 1] = "<div>" .. escape(line) .. "</div>"
  end
  for _, item in ipairs(bridgeList(tableOrEmpty(state.activity).activities)) do
    local total = tonumber(item.total_ms) or 0
    if total > 0 then
      local done = math.max(0, math.min(total, total - activityRemaining(item)))
      lines[#lines + 1] = '<progress aria-label="' .. escape(item.label) .. '" max="' .. tostring(total)
        .. '" value="' .. tostring(done) .. '"></progress>'
    end
  end
  setWidgetProperty(widget, "content",
    "<main><h2>Static</h2><p>Your current character's game state.</p>"
    .. table.concat(lines, "") .. "<p>Type /staticui to read this view in text. "
    .. "Use game commands for full detail and actions.</p></main>")
end

local function animateActivity()
  if activityTimer or widget == nil or characterId == nil then return end
  local snapshot = tableOrEmpty(state.activity)
  local ticking = #bridgeList(snapshot.activities) > 0
  for _, item in ipairs(bridgeList(snapshot.plots)) do
    if item.phase == "growing" then ticking = true end
  end
  if not ticking then return end
  activityTimer = tempTimer(1, function()
    activityTimer = false
    render()
    animateActivity()
  end)
end

local function receive(key, data)
  if key == "character" then
    local nextId = type(data) == "table" and str(data.id, "") or ""
    if nextId == "" then reset(); render(); return end
    if characterId ~= nextId then reset(); characterId = nextId end
    state.character = data
    if not activitySubscribed and type(sendGMCP) == "function" then
      activitySubscribed = sendGMCP("Core.Supports.Add", '["State.Activity.V1 1"]', false) == true
    end
  elseif characterId ~= nil then
    if key == "activity" then
      if type(data) ~= "table" or str(data.character_id, "") ~= characterId then return end
      local now = getCurrentTime()
      local observed = tonumber(data.observed_unix_ms) or now
      activityReceived = math.min(now, observed)
    end
    state[key] = type(data) == "table" and data or nil
  end
  render()
  animateActivity()
end

for key, packageName in pairs(keys) do
  local keyCopy = key
  onGMCPUpdate(packageName, function(data) receive(keyCopy, data) end)
end

registerCommand("staticui", function()
  print(summary())
end, "Read your Static overview in text")

function init()
  widget = createWidget({ type = "html", name = "static-overview",
    title = "Static", width = 420, height = 500, resizable = true, movable = true })
  -- When installed mid-session, use the already received identity first.
  local c = getGMCPData(keys.character)
  if type(c) == "table" and str(c.id, "") ~= "" then
    receive("character", c)
    for key, packageName in pairs(keys) do
      if key ~= "character" then receive(key, getGMCPData(packageName)) end
    end
  end
  render()
end

function onConnect() reset(); render() end
function onDisconnect() reset(); render() end
function cleanup() reset() end
