-- Static 2.0 first-party MudForge support pack.
--
-- Optional read-only diagnostics. MudForge owns room placement, exits,
-- metadata and doors; no support callback mutates the native map.

plugin = {
    id = "static2-support",
    name = "Static Support Pack",
    version = "0.3.6",
    author = "Static",
    description = "Static read-only room diagnostics"
}

local widget = createWidget({
    type = "canvas",
    title = "Static Map Intel",
    width = 430,
    height = 215,
    resizable = true,
    movable = true,
    visible = true
})

local SHORT = {
    north = "n",
    south = "s",
    east = "e",
    west = "w",
    northeast = "ne",
    northwest = "nw",
    southeast = "se",
    southwest = "sw",
    up = "u",
    down = "d",
    n = "n",
    s = "s",
    e = "e",
    w = "w",
    ne = "ne",
    nw = "nw",
    se = "se",
    sw = "sw",
    u = "u",
    d = "d"
}

local COMPASS_ORDER = {
    "n", "ne", "e", "se", "s", "sw", "w", "nw", "u", "d"
}

local TERRAIN_COLORS = {
    ["default"] = "#3b82f6",
    ["inside"] = "#374151",
    ["field"] = "#22c55e",
    ["forest"] = "#0f766e",
    ["water"] = "#2563eb",
    ["city"] = "#8b5cf6",
    ["road"] = "#64748b",
    ["promenade"] = "#47a6a0",
    ["beach"] = "#d7bc83",
    ["boardwalk"] = "#a58b68",
    ["dock"] = "#a27453",
    ["marina"] = "#348baf",
    ["ferry"] = "#5b87b2",
    ["park"] = "#65a36e",
    ["station"] = "#b08dc5",
    ["venue"] = "#986dba"
}



local state = {
    room = false,
    rich_room = false,
    status = false,
    wrong_dir = false,
    map_ready = false,
    map_warning = false
}

-- MudForge bridges JavaScript arrays into Lua-shaped objects. Depending on the
-- call path, keys can be numeric 0-based, string "0"-based, or ordinary Lua
-- 1-based. Normalize them before iterating. pairs is the unordered fallback.
local function bridge_list(value)
    local out = {}
    local i = 0

    if type(value) ~= "table" then
        return out
    end

    while true do
        local item = value[i]
        if item == nil then
            item = value[tostring(i)]
        end
        if item == nil then
            break
        end
        table.insert(out, item)
        i = i + 1
    end

    if #out > 0 then
        return out
    end

    i = 1
    while true do
        local item = value[i]
        if item == nil then
            item = value[tostring(i)]
        end
        if item == nil then
            break
        end
        table.insert(out, item)
        i = i + 1
    end

    if #out > 0 then
        return out
    end

    for _, item in pairs(value) do
        table.insert(out, item)
    end

    return out
end

local function safe_number(value, fallback)
    local number = tonumber(value)
    if number == nil then
        return fallback
    end
    return number
end

local function text_or(value, fallback)
    if value == nil
        or value == false
        or value == ""
        or tostring(value) == "undefined" then
        return fallback
    end
    return tostring(value)
end

local function short_dir(direction)
    local key = string.lower(text_or(direction, ""))
    return SHORT[key] or key
end

local function current_room_coordinates(room)
    if type(room) ~= "table" then
        return nil, nil, nil
    end

    local coord = type(room.coord) == "table" and room.coord or room
    return tonumber(coord.x), tonumber(coord.y), tonumber(coord.z)
end

local function desired_compass_destination(room, direction)
    if type(room) ~= "table" or type(room.exits) ~= "table" then
        return nil
    end

    return tonumber(room.exits[direction])
end

local function compass_exits(room)
    local visible = {}

    for _, direction in ipairs(COMPASS_ORDER) do
        if desired_compass_destination(room, direction) ~= nil then
            table.insert(visible, direction)
        end
    end

    if #visible == 0 then
        return "(none)"
    end

    return table.concat(visible, " ")
end

local function named_exits(room)
    local commands = {}

    if type(room) ~= "table" then
        return "(none)"
    end

    for _, edge in ipairs(bridge_list(room.special_exits)) do
        if type(edge) == "table"
            and type(edge.command) == "string"
            and edge.command ~= "" then
            table.insert(commands, edge.command)
        end
    end

    if #commands == 0 then
        return "(none)"
    end

    return table.concat(commands, " | ")
end

local function draw()
    setActiveWidget(widget)

    local width = safe_number(widgetInfo(widget, 3), 430)
    local room = type(state.room) == "table" and state.room or {}
    local x, y, z = current_room_coordinates(room)
    local terrain = text_or(room.terrain or room.environment, "default")
    local room_type = text_or(room.room_type, "?")
    local exposure = text_or(room.exposure, "?")
    local terrain_source = text_or(room.terrain_source, "?")
    local accent = TERRAIN_COLORS[terrain] or "#14b8a6"

    clear("#0b0d12")
    drawRect(0, 0, width, 5, accent)

    drawText(
        text_or(room.name, "Waiting for Static Room.Info"),
        12,
        28,
        "#f8fafc")

    drawText(
        "room " .. text_or(room.num, "?")
            .. "  area " .. text_or(room.area or room.zone, "?"),
        12,
        49,
        "#94a3b8")

    drawText(
        "terrain " .. terrain
            .. "  type " .. room_type
            .. "  exposure " .. exposure,
        12,
        69,
        accent)

    drawText(
        "source " .. terrain_source
            .. "  xyz "
            .. text_or(x, "?") .. ","
            .. text_or(y, "?") .. ","
            .. text_or(z, "?"),
        12,
        89,
        "#94a3b8")

    drawText(
        "exits: " .. compass_exits(room),
        12,
        111,
        "#cbd5e1")

    drawText(
        "named: " .. named_exits(room),
        12,
        132,
        "#cbd5e1")

    if type(state.wrong_dir) == "string"
        and state.wrong_dir ~= "" then
        drawText(
            "server says no route: " .. state.wrong_dir,
            12,
            153,
            "#f59e0b")
    else
        local status = type(state.status) == "table" and state.status or {}
        local enemy = text_or(status.enemy, "")
        if enemy ~= "" then
            drawText(
                "target: " .. enemy
                    .. "  " .. text_or(status.enemypct, "?") .. "%",
                12,
                153,
                "#f59e0b")
        end
    end

    if type(state.map_warning) == "string"
        and state.map_warning ~= "" then
        drawText(
            state.map_warning,
            12,
            176,
            "#ef4444")
    else
        drawText(
            "native MudForge bar: Health / Focus / Stamina",
            12,
            176,
            "#64748b")
    end

    drawText(
        "Static Support Pack v" .. plugin.version,
        12,
        198,
        "#64748b")
end

local function refresh()
    state.room = getGMCPData("Room.Info") or false
    state.rich_room = getGMCPData("State.Room.V1") or false
    state.status = getGMCPData("Char.Status") or false
end

onGMCPUpdate("Room.Info", function(data)
    state.room = type(data) == "table" and data or false
    state.wrong_dir = false
    draw()
end)

onGMCPUpdate("Room.WrongDir", function(data)
    local direction = short_dir(data)
    state.wrong_dir = direction ~= "" and direction or false
    draw()
end)

onGMCPUpdate("State.Room.V1", function(data)
    state.rich_room = type(data) == "table" and data or false
    draw()
end)

onGMCPUpdate("Char.Status", function(data)
    state.status = type(data) == "table" and data or false
    draw()
end)

registerWidgetEvent(widget, "resize", function(_event)
    draw()
end)

function init()
    refresh()

    onMapReady(function()
        state.map_ready = true
        draw()
    end)

    draw()
    print("Static Support Pack v" .. plugin.version .. " loaded.")
end

function onPluginEnable()
    refresh()
    draw()
end

function onConnect()
    state.wrong_dir = false
    state.map_warning = false
end

function onDisconnect()
    state.room = false
    state.rich_room = false
    state.status = false
    state.wrong_dir = false
    state.map_warning = false
end

function cleanup()
    -- No private route ledger or gameplay state is owned by this pack.
end
