-- Static 2.0 first-party MudForge support pack.
--
-- v0.3 lets MudForge's native status bar own Health/Focus/Stamina and uses
-- MudForge's native mapper record/patch/exit API for authoritative Static
-- ordinary topology. Named exits remain visible but are not persisted until
-- their add/remove ownership contract is equally proven.

plugin = {
    id = "static2-support",
    name = "Static Support Pack",
    version = "0.3.5",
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

    if roomExists(vnum) ~= true then
        -- Stock MudForge owns all placement, including positioned rooms.
        -- Legacy packs wrote native +Y into a screen -Y map. Never repeat it.
        state.map_warning = "room awaits native movement placement"
        return
    end

    local fields = {
        name = text_or(room.name, "Room " .. tostring(vnum)),
        area = text_or(room.zone, "static"),
        terrain = string.lower(
            text_or(room.terrain or room.environment, "default"))
    }

    -- Metadata only: no XYZ or map-global preference writes during arrivals.
    local ok = updateMapRoom(vnum, fields)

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

-- Only inverse operations of our legacy writer are candidates: keep Y or negate
-- Y. Solve compass constraints together, including mixed old/corrected records.
-- No guessed origin, new rooms, database replacement or topology writes.
local repair_key = "static2.mapper.yrepair.v1"
local repair_preview = false
local vectors = {
    n={0,-1,0}, s={0,1,0}, e={1,0,0}, w={-1,0,0},
    ne={1,-1,0}, nw={-1,-1,0}, se={1,1,0}, sw={-1,1,0},
    u={0,0,1}, d={0,0,-1}
}
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<math.huge
end
local function map_snapshot()
    if not state.map_ready or type(getAreaList)~="function"
        or type(getAreaRooms)~="function" or type(getMapRoom)~="function"
        or type(getMapUserData)~="function" or type(setMapUserData)~="function" then
        return nil, "MudForge 2.0.6967 map APIs required; nothing changed"
    end
    local rooms, ids = {}, {}
    for area in pairs(getAreaList() or {}) do
        for _, value in ipairs(bridge_list(getAreaRooms(area))) do
            local id = tonumber(value)
            if id and not rooms[id] then
                local r = getMapRoom(id)
                if type(r)~="table" or not finite(r.x) or not finite(r.y) or not finite(r.z) then
                    return nil, "Map contains unreadable coordinates; nothing changed"
                end
                rooms[id]=r; table.insert(ids,id)
            end
        end
    end
    table.sort(ids)
    local fingerprint={}
    for _,id in ipairs(ids) do
        local r=rooms[id]
        table.insert(fingerprint,string.format("%.17g:%.17g:%.17g:%.17g:%s",id,r.x,r.y,r.z,tostring(r.area or r.zone)))
        local keys={}; for d in pairs(r.exits or {}) do table.insert(keys,d) end
        table.sort(keys)
        for _,d in ipairs(keys) do table.insert(fingerprint,tostring(d).."="..tostring(r.exits[d])) end
    end
    return {rooms=rooms,ids=ids,fingerprint=table.concat(fingerprint,"|")}
end
local function signed(value) if value<0 then return -1 elseif value>0 then return 1 end return 0 end
local function edge_ok(a,b,v,ay,by)
    return signed(b.x-a.x)==v[1] and signed(by-ay)==v[2] and signed(b.z-a.z)==v[3]
end
local function changes_safe(snapshot, changes)
    local occupied={}
    for _,id in ipairs(snapshot.ids) do
        local r=snapshot.rooms[id];local y=changes[id] or r.y
        local key=string.format("%.17g:%.17g:%.17g",r.x,y,r.z)
        local other=occupied[key]
        if other and (changes[id]~=nil or changes[other]~=nil) then
            -- Independent areas may already share a cell. Retain such existing
            -- overlap, but never introduce an overlap between distinct old cells.
            local old=snapshot.rooms[other]
            if r.x~=old.x or r.y~=old.y or r.z~=old.z then return false end
        end
        occupied[key]=id
    end
    return true
end
-- Linear-time 2-SAT with iterative DFS, so large maps do not exhaust Lua's stack.
local function solve(component, edges, rooms)
    -- Preserve the original relative layout when the whole component is legacy.
    local mirrored=true
    for _,e in ipairs(edges) do
        local a,b=rooms[e[1]],rooms[e[2]]
        if not edge_ok(a,b,e[3],-a.y,-b.y) then mirrored=false;break end
    end
    if mirrored then
        local changed={};for _,id in ipairs(component) do if rooms[id].y~=0 then changed[id]=-rooms[id].y end end
        return changed
    end
    local index={};for i,id in ipairs(component) do index[id]=i end
    local graph,reverse={},{}
    for i=1,#component*2 do graph[i]={};reverse[i]={} end
    local function opposite(n) if n%2==0 then return n-1 end return n+1 end
    local function imply(a,b) table.insert(graph[a],b);table.insert(reverse[b],a) end
    for _,e in ipairs(edges) do
        local a,b,v=rooms[e[1]],rooms[e[2]],e[3]
        for x=0,1 do for y=0,1 do
            if not edge_ok(a,b,v,x==1 and -a.y or a.y,y==1 and -b.y or b.y) then
                local p=index[e[1]]*2-1+x;local q=index[e[2]]*2-1+y
                imply(p,opposite(q));imply(q,opposite(p))
            end
        end end
    end
    local seen,order={},{}
    for root=1,#graph do if not seen[root] then
        local stack={{root,1}};seen[root]=true
        while #stack>0 do
            local top=stack[#stack];local nextnode=graph[top[1]][top[2]]
            if nextnode then top[2]=top[2]+1;if not seen[nextnode] then seen[nextnode]=true;table.insert(stack,{nextnode,1}) end
            else table.insert(order,top[1]);table.remove(stack) end
        end
    end end
    local group={};local count=0
    for i=#order,1,-1 do local root=order[i];if not group[root] then
        count=count+1;group[root]=count;local stack={root}
        while #stack>0 do local node=table.remove(stack)
            for _,n in ipairs(reverse[node]) do if not group[n] then group[n]=count;table.insert(stack,n) end end
        end
    end end
    local changed={}
    for i,id in ipairs(component) do
        if group[i*2-1]==group[i*2] then return nil end
        if group[i*2]>group[i*2-1] and rooms[id].y~=0 then changed[id]=-rooms[id].y end
    end
    for _,e in ipairs(edges) do
        local a,b=rooms[e[1]],rooms[e[2]]
        if not edge_ok(a,b,e[3],changed[e[1]] or a.y,changed[e[2]] or b.y) then return nil end
    end
    return changed
end
local function preview_repair()
    repair_preview=false
    local s,err=map_snapshot();if not s then print(err);return end
    local neighbors,edges={},{}
    for _,id in ipairs(s.ids) do neighbors[id]={};edges[id]={} end
    for _,id in ipairs(s.ids) do
        for direction,to in pairs(s.rooms[id].exits or {}) do
            local v=vectors[short_dir(direction)];to=tonumber(to)
            if v and s.rooms[to] and to~=id then
                table.insert(edges[id],{id,to,v})
                table.insert(neighbors[id],to);table.insert(neighbors[to],id)
            end
        end
    end
    local seen,changes={},{};local skipped,components=0,0
    for _,root in ipairs(s.ids) do if not seen[root] then
        local component={};local stack={root};seen[root]=true;local members={}
        while #stack>0 do local id=table.remove(stack);members[id]=true;table.insert(component,id)
            for _,to in ipairs(neighbors[id]) do if not seen[to] then seen[to]=true;table.insert(stack,to) end end
        end
        local relevant={};local bad=false
        for _,id in ipairs(component) do for _,e in ipairs(edges[id]) do
            table.insert(relevant,e)
            if not edge_ok(s.rooms[e[1]],s.rooms[e[2]],e[3],s.rooms[e[1]].y,s.rooms[e[2]].y) then bad=true end
        end end
        if bad then
            local proposed=solve(component,relevant,s.rooms)
            if proposed then
                for id,y in pairs(proposed) do changes[id]=y end
                components=components+1
            else skipped=skipped+1 end
        end
    end end
    if not changes_safe(s,changes) then print("Repair refused: target cells overlap existing rooms. Nothing changed.");return end
    local rows={}
    for _,id in ipairs(s.ids) do if changes[id]~=nil then
        local r=s.rooms[id];table.insert(rows,{id,r.x,r.y,r.z,changes[id]})
    end end
    repair_preview={fingerprint=s.fingerprint,rows=rows}
    print("Static map repair PREVIEW: "..#rows.." Y positions in "..components.." components; "..skipped.." ambiguous components unchanged.")
    print("Only legacy Y signs change. IDs, X/Z, notes, metadata, exits and map database stay intact.")
    if #rows>0 then print("Review the affected IDs below; /static repair apply confirms; /static repair undo restores positions.") end
    for _,r in ipairs(rows) do print(string.format("Room %.0f: Y %.17g -> %.17g",r[1],r[3],r[5])) end
    if skipped>0 then print("Inconsistent/custom layouts cannot be inferred safely. Use native room-position editing; keep your map export. No database reset is needed.") end
end
local function encode_journal(rows,status)
    local lines={"STATICY1 "..status}
    for _,r in ipairs(rows) do table.insert(lines,string.format("%.17g %.17g %.17g %.17g %.17g",r[1],r[2],r[3],r[4],r[5])) end
    return table.concat(lines,"\n")
end
local function decode_journal(text)
    if type(text)~="string" or not text:match("^STATICY1 %a+\n") then return nil end
    local rows={}
    for line in text:gmatch("[^\n]+") do if not line:match("^STATICY1 ") then
        local row={};for n in line:gmatch("%S+") do local value=tonumber(n);if not finite(value) then return nil end;table.insert(row,value) end
        if #row~=5 then return nil end;table.insert(rows,row)
    end end
    return rows
end
local function save_journal(rows,status)
    local text=encode_journal(rows,status)
    return setMapUserData(repair_key,text)~=false and getMapUserData(repair_key)==text
end
local function restore_rows(rows)
    local s,err=map_snapshot();if not s then print(err);return false end
    local changes={}
    for _,r in ipairs(rows) do local room=s.rooms[r[1]]
        if not room or room.x~=r[2] or room.z~=r[4] or (room.y~=r[3] and room.y~=r[5]) then
            print("Undo refused: a repaired room was moved/removed since the checkpoint. Journal retained.");return false
        end
        if room.y~=r[3] then changes[r[1]]=r[3] end
    end
    if not changes_safe(s,changes) then print("Undo refused: another room now occupies a target cell. Journal retained.");return false end
    for _,r in ipairs(rows) do if changes[r[1]]~=nil then
        if updateMapRoom(r[1],{y=r[3]})==false or getMapRoom(r[1]).y~=r[3] then
            print("Undo interrupted by native API failure; journal retained. Retry /static repair undo.");return false
        end
    end end
    return true
end
local function repair_command(action)
    if action=="preview" then preview_repair();return end
    local s,err=map_snapshot();if not s then print(err);return end
    local journal=getMapUserData(repair_key)
    if action=="status" then print(journal and "Repair checkpoint present; /static repair undo is available." or "No repair checkpoint in this map.");return end
    if action=="undo" then
        local rows=decode_journal(journal)
        if not rows then print("No readable repair journal; nothing changed.");return end
        if restore_rows(rows) then
            setMapUserData(repair_key,nil);repair_preview=false
            print("Original Y positions restored; later non-position edits retained.")
        end
        return
    end
    if action~="apply" then print("Usage: /static repair preview|apply|undo|status");return end
    if journal then print("Existing repair journal retained; undo it before another repair.");return end
    local p=repair_preview
    if not p or p.fingerprint~=s.fingerprint then print("Preview stale or missing; run /static repair preview again.");return end
    if #p.rows==0 then print("No safe Y-sign repairs proposed; nothing changed.");return end
    if not save_journal(p.rows,"pending") then print("Cannot verify durable native-map repair journal; nothing changed.");return end
    for _,r in ipairs(p.rows) do
        if updateMapRoom(r[1],{y=r[5]})==false or getMapRoom(r[1]).y~=r[5] then
            print("Native repair write failed; restoring original positions.")
            if restore_rows(p.rows) then setMapUserData(repair_key,nil) end
            repair_preview=false;return
        end
    end
    if not save_journal(p.rows,"applied") then print("Positions repaired; pending undo journal retained. Check /static repair status.")
    else print("Map Y-sign repair applied. Native mapping now retains these positions without this plugin. Undo journal saved.") end
    repair_preview=false
end

registerCommand("static", function(args)
    refresh()
    args = bridge_list(args)
    if args[1] == "repair" then repair_command(args[2]); return end
    if args[1] == "terrain" then
        repair_known_stillwake_terrains()
        return
    end
    if type(args) == "table" and args[1] ~= nil then
        print("Usage: /static [terrain|repair preview|apply|undo|status]")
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
end, "Static diagnostics; /static repair preview|apply|undo|status; /static terrain")

function init()
    refresh()

    onMapReady(function()
        state.map_ready = true

        repair_preview = false -- map/world switch invalidates pending consent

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
