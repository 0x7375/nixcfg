--!nonstrict
local M = {}

function M.copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for k, v in pairs(value) do result[k] = M.copy(v) end
  return result
end

local function round(n) return math.floor(n + 0.5) end
function M.modeKey(mode)
  if not mode then return "" end
  return string.format("%dx%d@%.3fHz", mode.width, mode.height, round(mode.refresh * 1000) / 1000)
end

function M.parse(raw)
  if type(raw) ~= "table" then return nil end
  local outputs = {}
  for _, e in ipairs(raw) do
    if type(e.name) ~= "string" or type(e.modes) ~= "table" then return nil end
    local modes, current, preferred, seen = {}, nil, nil, {}
    for _, m in ipairs(e.modes) do
      if type(m.width) == "number" and type(m.height) == "number" and type(m.refresh) == "number" then
        local key = M.modeKey(m)
        if not seen[key] then
          seen[key] = m
          table.insert(modes, m)
        end
        if m.current then current = seen[key] end
        if m.preferred then preferred = seen[key] end
      end
    end
    table.sort(modes, function(a, b)
      if a.width * a.height == b.width * b.height then return a.refresh > b.refresh end
      return a.width * a.height > b.width * b.height
    end)
    local pos = type(e.position) == "table" and e.position or {}
    table.insert(outputs, {
      name = e.name, make = type(e.make) == "string" and e.make or "",
      model = type(e.model) == "string" and e.model or "",
      serial = type(e.serial) == "string" and e.serial or "",
      enabled = e.enabled == true, modes = modes,
      mode = current or preferred or modes[1],
      x = tonumber(pos.x) or 0, y = tonumber(pos.y) or 0,
      scale = tonumber(e.scale) or 1, transform = type(e.transform) == "string" and e.transform or "normal",
    })
  end
  table.sort(outputs, function(a, b) return a.name < b.name end)
  return outputs
end

function M.find(outputs, name)
  for _, o in ipairs(outputs) do if o.name == name then return o end end
end

function M.enabled(outputs)
  local result = {}
  for _, o in ipairs(outputs) do if o.enabled then table.insert(result, o) end end
  return result
end

function M.size(o)
  if not o.mode then return 0, 0 end
  local w, h = o.mode.width, o.mode.height
  if o.transform == "90" or o.transform == "270" or o.transform == "flipped-90" or o.transform == "flipped-270" then
    w, h = h, w
  end
  local scale = o.scale
  local decimal = round(scale * 100) / 100
  if math.abs(scale - decimal) <= 1 / 512 then scale = decimal end
  return math.floor(w / scale + 1e-7), math.floor(h / scale + 1e-7)
end

function M.bounds(outputs)
  local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
  for _, o in ipairs(M.enabled(outputs)) do
    local w, h = M.size(o)
    x1, y1 = math.min(x1, o.x), math.min(y1, o.y)
    x2, y2 = math.max(x2, o.x + w), math.max(y2, o.y + h)
  end
  if x1 == math.huge then return 0, 0, 1920, 1080 end
  return x1, y1, x2, y2
end

local function overlap(a, b)
  local aw, ah = M.size(a)
  local bw, bh = M.size(b)
  return math.min(a.x + aw, b.x + bw) - math.max(a.x, b.x),
    math.min(a.y + ah, b.y + bh) - math.max(a.y, b.y)
end

function M.validate(outputs)
  local lit = M.enabled(outputs)
  if #lit == 0 then return "At least one display must remain enabled." end
  for i, a in ipairs(lit) do
    if not a.mode or a.scale <= 0 then return "Invalid mode or scale for " .. a.name end
    for j = i + 1, #lit do
      local x, y = overlap(a, lit[j])
      if x > 1 and y > 1 then return a.name .. " overlaps " .. lit[j].name .. "." end
    end
  end
  local reached = {[lit[1].name] = true}
  local changed = true
  while changed do
    changed = false
    for _, a in ipairs(lit) do
      if reached[a.name] then
        for _, b in ipairs(lit) do
          if not reached[b.name] then
            local x, y = overlap(a, b)
            if (math.abs(x) <= 1 and y > 1) or (math.abs(y) <= 1 and x > 1) then
              reached[b.name], changed = true, true
            end
          end
        end
      end
    end
  end
  for _, o in ipairs(lit) do
    if not reached[o.name] then return "Displays must share an edge; check for gaps." end
  end
  return nil
end

function M.sameIdentity(a, b)
  if #a ~= #b then return false end
  for _, o in ipairs(a) do
    local other = M.find(b, o.name)
    if not other or o.make ~= other.make or o.model ~= other.model or o.serial ~= other.serial then return false end
  end
  return true
end

local function sameMode(a, b) return M.modeKey(a.mode) == M.modeKey(b.mode) end
local function sameScale(a, b) return math.abs(a.scale - b.scale) < 0.00001 end
function M.same(a, b)
  if not M.sameIdentity(a, b) then return false end
  for _, o in ipairs(a) do
    local other = M.find(b, o.name)
    if o.enabled ~= other.enabled then return false end
    if o.enabled and (not sameMode(o, other) or not sameScale(o, other) or o.x ~= other.x or o.y ~= other.y or o.transform ~= other.transform) then return false end
  end
  return true
end

function M.args(before, after)
  local argv = {"wlr-randr"}
  for _, o in ipairs(after) do
    local old = M.find(before, o.name)
    if not old then return nil end
    local flags = {}
    local function flag(name, value)
      table.insert(flags, name)
      if value ~= nil then table.insert(flags, tostring(value)) end
    end
    if not o.enabled then
      if old.enabled then flag("--off") end
    else
      local enabling = not old.enabled
      if enabling then flag("--on") end
      if enabling or not sameMode(old, o) then flag("--mode", M.modeKey(o.mode)) end
      if enabling or not sameScale(old, o) then flag("--scale", string.format("%.6f", o.scale)) end
      if enabling or old.transform ~= o.transform then flag("--transform", o.transform) end
      if enabling or old.x ~= o.x or old.y ~= o.y then flag("--pos", string.format("%d,%d", o.x, o.y)) end
    end
    if #flags > 0 then
      table.insert(argv, "--output")
      table.insert(argv, o.name)
      for _, f in ipairs(flags) do table.insert(argv, f) end
    end
  end
  return argv
end

return M
