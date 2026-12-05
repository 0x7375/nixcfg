--!nonstrict
local L = require("./layout.luau")
local C = require("./controls.luau")
local outputs, selected = {}, ""
local busy, opened, advanced = false, false, false
local status, failed = "", false
local render

local function refresh()
  busy = true
  render()
  C.query(function(found, err)
    busy = false
    if found then
      outputs = found
      if not L.find(outputs, selected) then selected = outputs[1] and outputs[1].name or "" end
    else
      status, failed = err or "Could not read displays.", true
    end
    render()
  end)
end

local function change(o, flags)
  if busy then return end
  local argv = {"wlr-randr", "--output", o.name}
  for _, f in ipairs(flags) do table.insert(argv, f) end
  busy, status, failed = true, "", false
  render()
  C.run(argv, function(r)
    if r.exitCode ~= 0 then status, failed = r.stderr ~= "" and r.stderr or "Apply failed.", true end
    refresh()
  end)
end

local function pick(o)
  selected = o.name
  render()
end

local function monitorCard(o)
  local picker
  if #outputs <= 3 then
    picker = C.segments(outputs, function(v) return v.name end, function(v) return v.name == selected end,
      pick, not busy, nil, function(v) return v.enabled and "device-desktop" or "device-desktop-off" end)
  else
    local names, index = {}, 1
    for i, v in ipairs(outputs) do
      names[i] = v.name .. (v.model ~= "" and "  ·  " .. v.model or "")
      if v.name == selected then index = i end
    end
    picker = C.select("monitor", names, index, function(i) if outputs[i] then pick(outputs[i]) end end, not busy)
  end
  local summary = "Currently off"
  if o.enabled and o.mode then
    summary = string.format("%dx%d · %.4g Hz · %.4gx", o.mode.width, o.mode.height, o.mode.refresh, math.floor(o.scale * 100 + .5)/100)
  end
  if o.model ~= "" then summary = o.model .. "  ·  " .. summary end
  local last = o.enabled and #L.enabled(outputs) <= 1
  return C.card("Monitor", {picker, ui.row({gap = 8, align = "center"}, {
    C.caption(summary, nil, true), ui.label({text = last and "Last output" or "On", fontSize = 12,
      color = last and "on_surface_variant" or "on_surface"}),
    ui.toggle({checked = o.enabled, enabled = not busy and not last, onChange = function(v)
      local on = v == true or v == "true"
      if not on and #L.enabled(outputs) <= 1 then return end
      if on then
        local _, y, x = L.bounds(outputs)
        change(o, {"--on", "--pos", string.format("%d,%d", x, y)})
      else change(o, {"--off"}) end
    end})})})
end

local function modeCard(o)
  local resolutions, groups, current = {}, {}, 1
  for _, m in ipairs(o.modes) do
    local res = string.format("%dx%d", m.width, m.height)
    if not groups[res] then table.insert(resolutions, res); groups[res] = {} end
    table.insert(groups[res], m)
  end
  local res = o.mode and string.format("%dx%d", o.mode.width, o.mode.height) or resolutions[1]
  for i, v in ipairs(resolutions) do if v == res then current = i end end
  local live = o.enabled and not busy and #resolutions > 0
  local resolution = C.select("resolution", resolutions, current, function(i)
    if resolutions[i] then change(o, {"--mode", L.modeKey(groups[resolutions[i]][1])}) end
  end, live)
  local rates = groups[res] or {}
  local function rateLabel(m) return string.format("%.4g Hz", m.refresh) end
  local function active(m) return L.modeKey(m) == L.modeKey(o.mode) end
  local function rate(m) change(o, {"--mode", L.modeKey(m)}) end
  local control, align
  if #rates <= 8 then
    control = C.segments(rates, rateLabel, active, rate, live, #rates <= 3 and math.max(#rates, 1) or 4)
    align = #rates > 3 and "start" or nil
  else
    local labels, index = {}, 1
    for i, m in ipairs(rates) do labels[i] = rateLabel(m); if active(m) then index = i end end
    control = C.select("refresh", labels, index, function(i) if rates[i] then rate(rates[i]) end end, live)
  end
  return C.card("Mode", {C.field("Resolution", resolution), C.field("Refresh rate", control, align)})
end

local function scaleCard(o)
  local scales = {1, 1.25, 1.5, 1.75, 2, 2.25, 2.5, 3}
  local current = math.floor(o.scale * 100 + .5) / 100
  local found = false
  for _, s in ipairs(scales) do if math.abs(s-current) < .001 then found = true end end
  if not found then table.insert(scales, current); table.sort(scales) end
  local w, h = L.size(o)
  return C.card("Scale", {C.segments(scales, function(s) return string.format("%.4gx", s) end,
    function(s) return math.abs(s-current) < .001 end, function(s) change(o, {"--scale", tostring(s)}) end,
    o.enabled and not busy, 4), C.caption(string.format("Apps see %d × %d", w, h), "primary")})
end

local function advancedCard(o)
  local transforms = {"normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270"}
  local index = 1
  for i, v in ipairs(transforms) do if v == o.transform then index = i end end
  return C.card("Picture", {C.field("Rotation", C.select("rotation", transforms, index,
    function(i) if transforms[i] then change(o, {"--transform", transforms[i]}) end end, o.enabled and not busy))})
end

function onArrange()
  panel.close()
  noctalia.togglePanel("me/displays:arrange")
end

render = function()
  if not opened then return end
  local nodes = {C.header(advanced and "Advanced display" or "Display", {
    {advanced and "arrow-left" or "settings", advanced and "Back" or "Advanced display", function() advanced = not advanced; render() end, not busy},
    {"refresh", "Rescan outputs", function() status = ""; refresh() end, not busy},
    {"x", "Close", function() panel.close() end}})}
  local o = L.find(outputs, selected)
  if o then
    local cards = {monitorCard(o)}
    if advanced then table.insert(cards, advancedCard(o)) else
      table.insert(cards, modeCard(o)); table.insert(cards, scaleCard(o))
      if #L.enabled(outputs) > 1 then table.insert(cards, C.card("Arrangement", {
        ui.button({text = "Arrange displays", glyph = "layout", variant = "outline", onClick = "onArrange", enabled = not busy})})) end
    end
    table.insert(nodes, ui.scroll({flexGrow = 1, gap = 12}, cards))
  else
    table.insert(nodes, ui.column({flexGrow = 1, align = "center", justify = "center"}, {ui.label({text = busy and "Loading…" or "No displays"})}))
  end
  if status ~= "" then table.insert(nodes, ui.label({text = status, color = failed and "error" or "on_surface_variant", maxLines = 3})) end
  panel.render(ui.column({flexGrow = 1, gap = 12, align = "stretch"}, nodes))
end

function onOpen()
  opened, advanced, status, failed = true, false, "", false
  refresh()
end

function onClose() opened = false end
