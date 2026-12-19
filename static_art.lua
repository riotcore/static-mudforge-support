plugin = {
  id = "static-art", name = "Static Art", version = "1.0.0",
  description = "Optional still artwork for the subject you deliberately inspect."
}

-- Work supplies approved public stills here when publishing this optional plugin.
-- Keys are kind:id; values have title, description, width and rows, each row
-- containing printable ASCII glyphs and one XTerm-256 color index per cell.
-- No network URLs, terminal scraping, private portrait storage or game commands.
local catalogue = {}
local widget = nil
local enabled = false
local pinned = false
local subject = nil
local character = nil

local function escape(s)
  return tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
    :gsub('"', "&quot;"):gsub("'", "&#39;")
end
local function at(list, n)
  if type(list) ~= "table" then return nil end
  if list[0] ~= nil or list["0"] ~= nil then return list[n-1] or list[tostring(n-1)] end
  return list[n] or list[tostring(n)]
end
local function color(n)
  if type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n > 255 then return nil end
  local base={"#000000","#800000","#008000","#808000","#000080","#800080","#008080","#c0c0c0",
    "#808080","#ff0000","#00ff00","#ffff00","#0000ff","#ff00ff","#00ffff","#ffffff"}
  if n < 16 then return base[n+1] end
  if n >= 232 then local v=8+(n-232)*10;return string.format("#%02x%02x%02x",v,v,v) end
  local levels={0,95,135,175,215,255};n=n-16
  return string.format("#%02x%02x%02x",levels[math.floor(n/36)+1],levels[math.floor(n/6)%6+1],levels[n%6+1])
end
local function picture(art)
  if type(art) ~= "table" or type(art.width) ~= "number" or art.width%1 ~= 0
    or art.width < 1 or art.width > 100 or type(art.rows) ~= "table" then return nil end
  local lines={}
  for y=1,51 do
    local row=at(art.rows,y)
    if row == nil then break end
    if y>50 or type(row)~="table" or type(row.glyphs)~="string" or #row.glyphs~=art.width then return nil end
    local cells={}
    for x=1,art.width do
      local b=string.byte(row.glyphs,x);local c=color(at(row.colors,x))
      if b<32 or b>126 or not c then return nil end
      cells[#cells+1]='<span style="color:'..c..'">'..escape(row.glyphs:sub(x,x))..'</span>'
    end
    lines[#lines+1]=table.concat(cells)
  end
  if #lines==0 then return nil end
  return table.concat(lines,"\n"),#lines
end
local function render()
  if not widget then return end
  local art=subject and catalogue[subject] or nil
  local grid,height=picture(art)
  if not grid then
    setWidgetProperty(widget,"content","<p>No artwork for this subject.</p>");return
  end
  local width=tonumber(getWidgetProperty(widget,"width")) or 600
  local available=tonumber(getWidgetProperty(widget,"height")) or 400
  local size=math.max(1,math.min(22,(width-32)/(art.width*0.62),(available-100)/(height*1.15)))
  setWidgetProperty(widget,"content",'<main><h2>'..escape(art.title)..'</h2><pre aria-hidden="true" style="white-space:pre;line-height:1.15;font-family:monospace;font-size:'
    ..tostring(size)..'px">'..grid..'</pre><p>'..escape(art.description)..'</p></main>')
end
local function subscribe(on)
  if type(sendGMCP)=="function" then
    sendGMCP(on and "Core.Supports.Add" or "Core.Supports.Remove", '["State.Art.V1 1"]', false)
  end
end
registerCommand("staticart",function()
  enabled=not enabled;pinned=false;subject=nil
  setWidgetProperty(widget,"visible",enabled);subscribe(enabled);render()
end,"Toggle optional Static artwork")
registerCommand("staticartpin",function() pinned=not pinned end,"Pin or follow inspected artwork")
onGMCPUpdate("State.Art.V1",function(data)
  if not enabled or type(data)~="table" or data.version~=1 then return end
  -- Closing the widget never lets the next inspection reopen it.
  if getWidgetProperty(widget,"visible")==false then enabled=false;subject=nil;subscribe(false);return end
  if data.reader==true then enabled=false;subject=nil;setWidgetProperty(widget,"visible",false);subscribe(false);return end
  if pinned then return end
  if type(data.kind)~="string" or type(data.id)~="string" or #data.id>128
    or not data.id:match("^[a-z0-9_:.%-]*$") then subject=nil;render();return end
  subject=data.kind..":"..data.id;render()
end)
onGMCPUpdate("State.Character.V1",function(data)
  local id=type(data)=="table" and tostring(data.id or "") or ""
  if character~=id then subject=nil;pinned=false;render() end
  character=id
end)
function init()
  widget=createWidget({type="html",name="static-art",title="Static Art",width=640,height=440,
    visible=false,resizable=true,movable=true})
  registerWidgetEvent(widget,"resize",render);render()
end
local function clear()
  subject=nil;character=nil;pinned=false;enabled=false
  if widget then setWidgetProperty(widget,"visible",false);render() end
end
function onConnect() clear() end
function onDisconnect() clear() end
function cleanup() subscribe(false);clear() end
