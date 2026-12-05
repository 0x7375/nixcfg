--!nonstrict
local C = {}

function C.card(title, children)
  local nodes = {ui.label({text = title, fontSize = 15, fontWeight = "bold", color = "on_surface"})}
  for _, child in ipairs(children) do table.insert(nodes, child) end
  return ui.column({gap = 10, fill = "surface_container", border = "outline_variant", borderWidth = 1,
    radius = 12, padding = 16, align = "stretch"}, nodes)
end

function C.caption(text, color, grow)
  return ui.label({text = text, fontSize = 11, color = color or "on_surface_variant", maxLines = 1,
    flexGrow = grow and 1 or nil})
end

function C.field(label, control, align)
  return ui.row({gap = 10, align = align or "center"}, {
    ui.label({text = label, fontSize = 12, color = "on_surface_variant", width = 88,
      height = align == "start" and 34 or nil}), control})
end

function C.header(title, buttons)
  local nodes = {ui.label({text = title, fontSize = 18, fontWeight = "bold", color = "primary", flexGrow = 1})}
  for _, b in ipairs(buttons) do table.insert(nodes, ui.button({glyph = b[1], tooltip = b[2], onClick = b[3],
    enabled = b[4] ~= false, variant = "outline", controlSize = "sm"})) end
  return ui.row({align = "center", justify = "space_between", gap = 8}, nodes)
end

function C.select(key, values, active, pick, enabled)
  return ui.select({key = key, options = values, selectedIndex = active - 1, controlSize = "sm", flexGrow = 1,
    enabled = enabled, onChange = function(i) pick((tonumber(i) or -1) + 1) end})
end

function C.segments(values, label, active, pick, enabled, perRow, glyph)
  local rows, row = {}, {}
  perRow = perRow or math.max(#values, 1)
  for i, v in ipairs(values) do
    table.insert(row, ui.button({key = tostring(i), text = label(v), glyph = glyph and glyph(v) or nil,
      variant = active(v) and "primary" or "outline", controlSize = "sm", enabled = enabled, flexGrow = 1,
      onClick = function() pick(v) end}))
    if #row == perRow or i == #values then
      for _ = #row + 1, perRow do table.insert(row, ui.spacer({flexGrow = 1})) end
      table.insert(rows, ui.row({gap = 6, align = "center"}, row)); row = {}
    end
  end
  if #rows == 1 then return rows[1] end
  return ui.column({gap = 6, align = "stretch", flexGrow = 1}, rows)
end

function C.run(argv, done)
  if not noctalia.runAsync(argv, done) then done({exitCode = -1, stderr = "Could not start " .. argv[1]}) end
end

function C.query(done)
  C.run({"wlr-randr", "--json"}, function(r)
    if r.exitCode ~= 0 then done(nil, r.stderr); return end
    local ok, value = pcall(function() return require("./layout.luau").parse(noctalia.json.decode(r.stdout)) end)
    if ok and value then done(value) else done(nil, "Could not read displays.") end
  end)
end
return C
