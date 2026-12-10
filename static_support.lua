-- Static 2.0 first-party MudForge support pack.
--
-- v0.3 lets MudForge's native status bar own Health/Focus/Stamina and uses
-- MudForge's native mapper record/patch/exit API for authoritative Static
-- ordinary topology. Named exits remain visible but are not persisted until
-- their add/remove ownership contract is equally proven.

plugin = {
    id = "static2-support",
    name = "Static Support Pack",
    version = "0.3.4",
    author = "Static",
    description = "Static authoritative map reconciliation and diagnostics"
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

-- Sparse published terrain identities for already-mapped Stillwake rooms.
-- /static terrain patches terrain only, never creating nodes or exits.
-- Keep synchronized with the nine city WLD files (contract tested).
local STILLWAKE_KNOWN_TERRAINS = {
    [10000] = "promenade",
    [10005] = "promenade",
    [10010] = "promenade",
    [10036] = "promenade",
    [10042] = "promenade",
    [10048] = "promenade",
    [10055] = "promenade",
    [10084] = "promenade",
    [10087] = "city",
    [10092] = "promenade",
    [10095] = "city",
    [10100] = "promenade",
    [10114] = "dock",
    [10115] = "dock",
    [10116] = "dock",
    [10117] = "promenade",
    [10148] = "promenade",
    [10150] = "city",
    [10152] = "city",
    [10157] = "promenade",
    [10164] = "promenade",
    [10171] = "promenade",
    [10202] = "promenade",
    [10206] = "city",
    [10208] = "city",
    [10212] = "promenade",
    [10216] = "city",
    [10221] = "promenade",
    [10236] = "city",
    [10239] = "promenade",
    [10271] = "ferry",
    [10272] = "ferry",
    [10273] = "ferry",
    [10274] = "promenade",
    [10276] = "city",
    [10283] = "promenade",
    [10289] = "city",
    [10292] = "promenade",
    [10300] = "promenade",
    [10335] = "promenade",
    [10341] = "city",
    [10343] = "city",
    [10345] = "promenade",
    [10353] = "promenade",
    [10369] = "promenade",
    [10405] = "promenade",
    [10407] = "city",
    [10414] = "promenade",
    [10419] = "city",
    [10423] = "promenade",
    [10425] = "city",
    [10432] = "promenade",
    [10468] = "promenade",
    [10471] = "city",
    [10473] = "city",
    [10476] = "city",
    [10479] = "promenade",
    [10481] = "city",
    [10485] = "city",
    [10489] = "promenade",
    [10508] = "promenade",
    [10544] = "promenade",
    [10548] = "city",
    [10553] = "promenade",
    [10561] = "promenade",
    [10565] = "city",
    [10570] = "promenade",
    [10605] = "promenade",
    [10608] = "city",
    [10612] = "city",
    [10615] = "marina",
    [10616] = "marina",
    [10617] = "marina",
    [10618] = "promenade",
    [10623] = "city",
    [10626] = "city",
    [10628] = "promenade",
    [10644] = "beach",
    [10677] = "beach",
    [10685] = "beach",
    [10686] = "beach",
    [10687] = "beach",
    [10693] = "city",
    [10696] = "beach",
    [10698] = "city",
    [10704] = "beach",
    [10705] = "boardwalk",
    [10706] = "boardwalk",
    [10708] = "boardwalk",
    [10709] = "boardwalk",
    [10710] = "boardwalk",
    [10711] = "boardwalk",
    [10712] = "boardwalk",
    [10713] = "boardwalk",
    [10714] = "boardwalk",
    [10715] = "boardwalk",
    [10716] = "boardwalk",
    [10737] = "beach",
    [10740] = "city",
    [10745] = "beach",
    [10746] = "beach",
    [10747] = "beach",
    [10750] = "city",
    [10756] = "beach",
    [10775] = "promenade",
    [10804] = "promenade",
    [10810] = "city",
    [10811] = "city",
    [10812] = "promenade",
    [10813] = "beach",
    [10814] = "beach",
    [10819] = "promenade",
    [10821] = "city",
    [10825] = "promenade",
    [10846] = "promenade",
    [10850] = "promenade",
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

local function reconcile_compass_exits(vnum, room)
    for _, direction in ipairs(COMPASS_ORDER) do
        local destination =
            desired_compass_destination(room, direction)

        -- Canonical MudForge mapper API: nil destination removes a stale edge.
        local ok = setMapExit(vnum, direction, destination)
        if ok == false then
            state.map_warning =
                "MudForge refused Static exit " .. direction
        end
    end
end

local function apply_doors()
    if state.map_ready ~= true
        or type(state.room) ~= "table"
        or type(state.rich_room) ~= "table" then
        return
    end

    local vnum = tonumber(state.room.num or state.room.vnum)
    if vnum == nil or roomExists(vnum) ~= true then
        return
    end

    local doors = getDoors(vnum)
    if type(doors) ~= "table" then
        doors = {}
    end

    for _, edge in ipairs(bridge_list(state.rich_room.exits)) do
        if type(edge) == "table" and edge.door == true then
            local direction = short_dir(edge.direction)
            if direction ~= "" then
                local wanted = 1
                if edge.locked == true then
                    wanted = 3
                elseif edge.closed == true then
                    wanted = 2
                end

                if tonumber(doors[direction]) ~= wanted then
                    local ok = setDoor(vnum, direction, wanted)
                    if ok == false then
                        state.map_warning =
                            "MudForge refused Static door " .. direction
                    end
                end
            end
        end
    end
end

local function reconcile_current_room()
    if state.map_ready ~= true or type(state.room) ~= "table" then
        return
    end

    local room = state.room
    local vnum = tonumber(room.num or room.vnum)
    local x, y, z = current_room_coordinates(room)

    if vnum == nil then
        state.map_warning = "room has no Static identity"
        return
    end

    local positioned = x ~= nil and y ~= nil and z ~= nil
    if positioned ~= true and roomExists(vnum) ~= true then
        -- The native mapper owns movement-based placement without coordinates.
        -- Never create a phantom origin or reuse the previous room's XYZ.
        state.map_warning = "room awaits native movement placement"
        return
    end

    local fields = {
        name = text_or(room.name, "Room " .. tostring(vnum)),
        area = text_or(room.zone, "static"),
        terrain = string.lower(
            text_or(room.terrain or room.environment, "default"))
    }

    if positioned == true then
        -- STATIC protocol/native: north = +Y. MudForge map API/renderers:
        -- north = -Y (screen space). Convert only at this client boundary;
        -- do not mutate Room.Info or flip authored/native geography.
        fields.x = x
        fields.y = -y
        fields.z = z
    end

    local ok
    if roomExists(vnum) == true then
        ok = updateMapRoom(vnum, fields)
    else
        ok = addMapRoom(vnum, fields)
    end

    if ok == false then
        state.map_warning =
            "MudForge refused Static room update"
        return
    end

    state.map_warning = false
    reconcile_compass_exits(vnum, room)
    -- State.Room.V1 arrives separately. Applying cached rich_room here can
    -- put the previous room's door flags on this newly selected map room.
end


local function repair_known_stillwake_terrains()
    if state.map_ready ~= true then
        print("Static terrain repair: map is not ready.")
        return
    end
    local room = state.room
    if type(room) ~= "table" then
        return
    end
    local vnum = tonumber(room.num or room.vnum)
    local expected = STILLWAKE_KNOWN_TERRAINS[vnum]
    if expected == nil then
        print("Static terrain repair: enter a known Stillwake repair room first.")
        return
    end
    local actual = string.lower(
        text_or(room.terrain or room.environment, "default"))
    if vnum == nil or actual ~= expected then
        print("Static terrain repair refused: current GMCP terrain "
            .. actual .. " differs from the published map (" .. expected
            .. "). Confirm live OLC metadata before repairing.")
        return
    end
    local changed, absent, rejected = 0, 0, 0
    for id, terrain in pairs(STILLWAKE_KNOWN_TERRAINS) do
        if roomExists(id) == true then
            -- Existing room metadata only: no map geometry, no discovery.
            local ok = updateMapRoom(id, {terrain = terrain})
            if ok == false then
                rejected = rejected + 1
            else
                changed = changed + 1
            end
        else
            absent = absent + 1
        end
    end
    reconcile_current_room()
    print("Static terrain repair: " .. changed
        .. " existing tiles refreshed, " .. absent
        .. " not mapped, " .. rejected .. " rejected.")
    print("No rooms, coordinates or exits were added or changed.")
end

local function remove_wrong_direction(direction)
    if state.map_ready ~= true or type(state.room) ~= "table" then
        return
    end

    local vnum = tonumber(state.room.num or state.room.vnum)
    local short = short_dir(direction)

    if vnum == nil or SHORT[short] == nil then
        return
    end

    local ok = setMapExit(vnum, short, nil)
    if ok == false then
        state.map_warning =
            "MudForge refused stale-exit removal " .. short
    end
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
    reconcile_current_room()
    draw()
end)

onGMCPUpdate("Room.WrongDir", function(data)
    local direction = short_dir(data)
    state.wrong_dir = direction ~= "" and direction or false
    remove_wrong_direction(direction)
    draw()
end)

onGMCPUpdate("State.Room.V1", function(data)
    state.rich_room = type(data) == "table" and data or false
    apply_doors()
    draw()
end)

onGMCPUpdate("Char.Status", function(data)
    state.status = type(data) == "table" and data or false
    draw()
end)

registerWidgetEvent(widget, "resize", function(_event)
    draw()
end)

registerCommand("static", function(args)
    refresh()
    if type(args) == "table" and args[1] == "terrain" then
        repair_known_stillwake_terrains()
        return
    end
    if type(args) == "table" and args[1] ~= nil then
        print("Usage: /static [terrain]")
        return
    end
    reconcile_current_room()

    local room = type(state.room) == "table" and state.room or {}
    local x, y, z = current_room_coordinates(room)

    print("Static Support Pack v" .. plugin.version)
    print(
        "Room: " .. text_or(room.num, "?")
            .. " " .. text_or(room.name, "?"))
    print(
        "Area: " .. text_or(room.area or room.zone, "?")
            .. "  Terrain: " .. text_or(room.terrain, "?")
            .. "  Type: " .. text_or(room.room_type, "?")
            .. "  Exposure: " .. text_or(room.exposure, "?"))
    print(
        "XYZ: " .. text_or(x, "?") .. ","
            .. text_or(y, "?") .. ","
            .. text_or(z, "?"))
    print("Exits: " .. compass_exits(room))
    print("Named: " .. named_exits(room))
    print(
        "MudForge native bar mapping: "
            .. "HP=Health, MP=Focus, MV=Stamina")
    if type(state.map_warning) == "string"
        and state.map_warning ~= "" then
        print("Map warning: " .. state.map_warning)
    end
end, "Show Static diagnostics; /static terrain repairs known map terrain")

function init()
    refresh()

    onMapReady(function()
        state.map_ready = true

        if getMapLinkStretch() ~= 0 then
            setMapLinkStretch(0)
        end

        reconcile_current_room()
        draw()
    end)

    draw()
    print("Static Support Pack v" .. plugin.version .. " loaded.")
end

function onPluginEnable()
    refresh()
    reconcile_current_room()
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
