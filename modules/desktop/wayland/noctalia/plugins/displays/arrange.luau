--!nonstrict
local L = require("./layout.luau")
local C = require("./controls.luau")
local W, H = 590, 260
local original, draft = {}, {}
local scale, selected, relative
local alignment = "Center"
local opened, busy = false, false
local status = ""
local render

local function round(v) return math.floor(v + 0.5) end

local function fit()
  local x1,y1,x2,y2 = L.bounds(draft)
  local w,h = 0,0
  for _,o in ipairs(L.enabled(draft)) do
    local ow,oh = L.size(o)
    w,h = w+ow,h+oh
  end
  scale = math.min((W-48)/math.max(1,w,x2-x1), (H-48)/math.max(1,h,y2-y1))
end

local function selectOutput(name)
  selected = name
  if relative == name or not L.find(draft, relative) then
    relative = nil
    for _,o in ipairs(L.enabled(draft)) do
      if o.name ~= name then relative = o.name; break end
    end
  end
end

local function place(name, anchor, side, align)
  local o,a = L.find(draft,name),L.find(draft,anchor)
  if busy or not o or not a or o == a then return end
  local w,h = L.size(o)
  local aw,ah = L.size(a)
  local fraction = align == "Start" and 0 or align == "End" and 1 or 0.5
  if side == "Left" or side == "Right" then
    o.x = side == "Left" and a.x-w or a.x+aw
    o.y = a.y+round((ah-h)*fraction)
  else
    o.x = a.x+round((aw-w)*fraction)
    o.y = side == "Above" and a.y-h or a.y+ah
  end
  selected,relative,status = name,anchor,""
  render()
end

local function boxes()
  local x1,y1,x2,y2 = L.bounds(draft)
  local ox,oy = W/2-(x1+x2)*scale/2,H/2-(y1+y2)*scale/2
  local result = {}
  for _,o in ipairs(L.enabled(draft)) do
    local w,h = L.size(o)
    table.insert(result,{name=o.name,x=round(o.x*scale+ox),y=round(o.y*scale+oy),
      r=round((o.x+w)*scale+ox),b=round((o.y+h)*scale+oy)})
  end
  return result
end

local function drop(name,target)
  local px,py = target:match("^(-?%d+),(-?%d+)$")
  px,py = tonumber(px),tonumber(py)
  if not px or not py then return end
  local best,dist
  for _,b in ipairs(boxes()) do
    if b.name ~= name then
      local dx = math.max(b.x-px,0,px-b.r)
      local dy = math.max(b.y-py,0,py-b.b)
      local d = dx*dx+dy*dy
      if not dist or d<dist then best,dist=b,d end
    end
  end
  if not best then return end
  local dx = (px-(best.x+best.r)/2)/math.max(1,best.r-best.x)
  local dy = (py-(best.y+best.b)/2)/math.max(1,best.b-best.y)
  local side = math.abs(dx)>math.abs(dy) and (dx<0 and "Left" or "Right") or (dy<0 and "Above" or "Below")
  place(name,best.name,side,alignment)
end

local function monitor(b)
  local w,h = b.r-b.x,b.b-b.y
  local active = b.name == selected
  return ui.dragSource({key="monitor-"..b.name,dragType="display",payload=b.name,
    width=w,height=h,gap=0,align="stretch",enabled=not busy,
    onClick=function() selectOutput(b.name); render() end}, {
    ui.column({width=w,height=h,gap=2,align="center",justify="center",radius=7,
      fill=active and "primary_container" or "surface_container_high",
      border=active and "primary" or "outline_variant",borderWidth=1}, {
      ui.glyph({name="device-desktop",size=math.min(24,math.max(10,h/3)),color=active and "primary" or "on_surface"}),
      ui.label({text=b.name,fontSize=11,maxWidth=math.max(1,w-4),maxLines=1,
        color=active and "on_primary_container" or "on_surface"})
    })
  })
end

local function empty(x,y,r,b)
  local value = string.format("%d,%d",round((x+r)/2),round((y+b)/2))
  return ui.dropZone({key=string.format("zone-%d-%d-%d-%d",x,y,r,b),accepts={"display"},
    value=value,onDrop=drop,width=r-x,height=b-y,gap=0,enabled=not busy})
end

local function region(x,y,r,b,items)
  if #items == 0 then return empty(x,y,r,b) end
  if #items == 1 then
    local a = items[1]
    if a.x==x and a.y==y and a.r==r and a.b==b then return monitor(a) end
  end
  local best
  local function consider(vertical,cut)
    if vertical and (cut<=x or cut>=r) or not vertical and (cut<=y or cut>=b) then return end
    local before,after = {},{}
    for _,a in ipairs(items) do
      local lo,hi = vertical and a.x or a.y,vertical and a.r or a.b
      if hi<=cut then table.insert(before,a)
      elseif lo>=cut then table.insert(after,a)
      else return end
    end
    local score = #before>0 and #after>0 and 1000-math.abs(#before-#after) or 0
    if not best or score>best.score then best={vertical=vertical,cut=cut,before=before,after=after,score=score} end
  end
  for _,a in ipairs(items) do
    consider(true,a.x); consider(true,a.r)
    consider(false,a.y); consider(false,a.b)
  end
  if not best then return nil end
  local v,c = best.vertical,best.cut
  local first,second
  if v then
    first,second = region(x,y,c,b,best.before),region(c,y,r,b,best.after)
  else
    first,second = region(x,y,r,c,best.before),region(x,c,r,b,best.after)
  end
  if not first or not second then return nil end
  local container = v and ui.row or ui.column
  return container({width=r-x,height=b-y,align="start",justify="start",gap=0,padding=0},{first,second})
end

local function preview()
  local items = boxes()
  for _,b in ipairs(items) do
    if b.x<0 or b.y<0 or b.r>W or b.b>H or b.r<=b.x or b.b<=b.y then return nil end
  end
  local content = region(0,0,W,H,items)
  if content then return ui.column({width=W,height=H,gap=0,align="start",fill="surface_container_low",radius=10},{content}) end
end

local function adopt(found)
  original,draft=found,L.copy(found)
  relative=nil
  local lit=L.enabled(draft)
  selectOutput(lit[1] and lit[1].name or "")
  fit()
end

local function refresh()
  busy=true; render()
  C.query(function(found,err)
    if not opened then return end
    busy=false
    if found then adopt(found) else status=err or "Could not read displays." end
    render()
  end)
end

local function apply()
  if busy or L.validate(draft) or L.same(original,draft) then return end
  busy=true; status=""; render()
  C.query(function(live,err)
    if not opened then return end
    if not live or not L.same(original,live) then
      busy=false; status=err or "Displays changed."
      if live then adopt(live) end
      render(); return
    end
    C.run(L.args(live,draft),function(r)
      if not opened then return end
      if r.exitCode~=0 then busy=false; status=r.stderr~="" and r.stderr or "Apply failed."; render(); return end
      C.query(function(actual,queryError)
        if not opened then return end
        busy=false
        if actual then original=actual; draft=L.copy(actual) else status=queryError or "Could not read displays." end
        render()
      end)
    end)
  end)
end

local function positioning()
  local names,anchors,index={}, {},1
  for _,o in ipairs(L.enabled(draft)) do
    if o.name~=selected then
      table.insert(anchors,o.name); table.insert(names,o.name)
      if o.name==relative then index=#anchors end
    end
  end
  local buttons = {C.select("relative",names,index,function(i) relative=anchors[i]; render() end,not busy)}
  for _,s in ipairs({{"Left","arrow-left"},{"Right","arrow-right"},{"Above","arrow-up"},{"Below","arrow-down"}}) do
    table.insert(buttons,ui.button({glyph=s[2],tooltip=s[1],variant="outline",controlSize="sm",enabled=not busy and relative~=nil,
      onClick=function() place(selected,relative,s[1],alignment) end}))
  end
  return ui.column({gap=8,align="stretch"},{
    ui.row({gap=6,align="center"},buttons),
    C.segments({"Start","Center","End"},function(v) return v end,function(v) return v==alignment end,
      function(v) alignment=v; render() end,not busy)
  })
end

render=function()
  if not opened then return end
  local nodes={C.header("Arrangement",{{"arrow-left","Back",function() panel.close(); noctalia.togglePanel("me/displays:panel") end},
    {"refresh","Refresh",function() status=""; refresh() end,not busy},{"x","Close",function() panel.close() end}})}
  if scale and #L.enabled(draft)>0 then
    local canvas = preview()
    if canvas then table.insert(nodes,ui.column({align="center"},{canvas}))
    else
      local lit=L.enabled(draft)
      table.insert(nodes,ui.column({height=H,justify="center",gap=8},{C.segments(lit,function(o) return o.name end,
        function(o) return o.name==selected end,function(o) selectOutput(o.name); render() end,not busy),
        ui.label({text="Layout preview unavailable",color="on_surface_variant",textAlign="center"})}))
    end
    if #L.enabled(draft)>1 then table.insert(nodes,positioning()) end
    local dirty,issue=not L.same(original,draft),L.validate(draft)
    local o=L.find(draft,selected)
    local info=o and string.format("%s  ·  %d, %d",o.name,o.x,o.y) or ""
    table.insert(nodes,ui.row({gap=8,align="center"},{C.caption(status~="" and status or issue or info,(status~="" or issue) and "error" or nil,true),
      ui.button({text="Reset",variant="outline",enabled=dirty and not busy,onClick=function() draft=L.copy(original); status=""; render() end}),
      ui.button({text="Apply",variant="primary",enabled=dirty and not busy and not issue,onClick=apply})}))
  else
    table.insert(nodes,ui.column({flexGrow=1,align="center",justify="center"},{ui.label({text=status~="" and status or (busy and "Loading…" or "No displays"),maxLines=3})}))
  end
  panel.render(ui.column({flexGrow=1,gap=12,align="stretch"},nodes))
end

function onOpen()
  opened,busy,status=true,false,""
  original,draft,scale={}, {},nil
  refresh()
end

function onClose() opened=false end
