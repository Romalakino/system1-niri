--!nonstrict

local DIR = noctalia.pluginDir() or ""
local CTL = DIR .. "/ledctl"

local state = {
  enabled = false,
  running = false,
  connected = false,
  mode = "ambient",
  brightness = 100,
  color = "#FFFFFF",
  current = "#000000",
  cpu = 0,
  audio = 0,
  beat = false,
  error = nil,
}

local opened = false
local refreshing = false
local busy = false
local refreshSeq = 0
local brightnessDraft = nil
local render
local refresh

local MODES = {
  ambient = { title = "Экран", hint = "Цвет экрана и приложений", glyph = "device-desktop" },
  solid = { title = "Цвет", hint = "Постоянный оттенок", glyph = "palette" },
  load = { title = "Нагрузка", hint = "CPU: зелёный → красный", glyph = "activity" },
  rainbow = { title = "Радуга", hint = "Плавный перелив", glyph = "sparkles" },
  music = { title = "Музыка", hint = "Цвет обложки · ярче на удар", glyph = "music" },
}

local function command(args, callback)
  if busy then return false end
  busy = true
  if opened then render() end
  local argv = { CTL }
  for _, value in ipairs(args) do argv[#argv + 1] = value end
  noctalia.runAsync(argv, function(result)
    busy = false
    if not result or result.exitCode ~= 0 then
      noctalia.notifyError("LED-лента", "Не удалось применить настройку")
      refresh()
      return
    end
    if callback then callback() end
    if opened then render() end
  end)
  return true
end

local function applyStatus(value)
  if type(value) ~= "table" then return end
  state.enabled = value.enabled == true
  state.running = value.running == true
  state.connected = value.connected == true
  state.mode = MODES[value.mode] and value.mode or "ambient"
  state.brightness = tonumber(value.brightness) or state.brightness
  state.color = value.color or state.color
  state.current = value.current or state.current
  state.cpu = tonumber(value.cpu) or 0
  state.audio = tonumber(value.audio) or 0
  state.beat = value.beat == true
  state.error = value.error
end

refresh = function()
  if refreshing then return end
  refreshing = true
  refreshSeq = refreshSeq + 1
  local seq = refreshSeq
  noctalia.runAsync({ CTL, "status" }, function(result)
    refreshing = false
    if seq ~= refreshSeq or not result or result.exitCode ~= 0 then return end
    local ok, value = pcall(noctalia.json.decode, result.stdout or "")
    if ok then applyStatus(value) end
    if opened then render() end
  end)
end

local function modeCard(id)
  local item = MODES[id]
  local selected = state.mode == id
  local callback = "onMode" .. id:sub(1, 1):upper() .. id:sub(2)
  return ui.column({
    flexGrow = 1,
    minHeight = 72,
    gap = 5,
    paddingH = 12,
    paddingV = 10,
    radius = 12,
    fill = selected and "primary/0.14" or "surface_variant/0.38",
    border = selected and "primary/0.50" or "on_surface/0.08",
    borderWidth = selected and 2 or 1,
    onClick = busy and nil or callback,
    opacity = busy and 0.65 or 1,
  }, {
    ui.row({ gap = 7, align = "center" }, {
      ui.glyph({ name = item.glyph, size = 16, color = selected and "primary" or "on_surface" }),
      ui.label({ text = item.title, fontSize = 12, fontWeight = "semibold", color = selected and "primary" or "on_surface" }),
      ui.spacer({ flexGrow = 1 }),
      selected and ui.glyph({ name = "check", size = 13, color = "primary" }) or ui.box({ width = 0, height = 0 }),
    }),
    ui.label({ text = item.hint, fontSize = 10.5, color = "on_surface/0.58", maxLines = 1 }),
  })
end

local function statusText()
  if not state.enabled then return "Выключена" end
  if not state.running then return "Сервис не запущен" end
  if not state.connected then return "Подключение по Bluetooth…" end
  if state.mode == "load" then return "CPU " .. tostring(math.floor(state.cpu + 0.5)) .. "%" end
  if state.mode == "music" then
    return state.beat and "Мягкое усиление на удар" or "Постоянный цвет обложки"
  end
  return MODES[state.mode].hint
end

local function previewCard()
  local preview = state.enabled and state.current or "#202020"
  return ui.row({
    gap = 12,
    align = "center",
    paddingH = 14,
    paddingV = 12,
    radius = 14,
    fill = "surface_variant/0.35",
    border = "on_surface/0.09",
    borderWidth = 1,
  }, {
    ui.box({ width = 48, height = 48, radius = 24, fill = preview, border = "on_surface/0.20", borderWidth = 1 }),
    ui.column({ gap = 2, flexGrow = 1 }, {
      ui.label({ text = MODES[state.mode].title, fontSize = 14, fontWeight = "semibold" }),
      ui.label({ text = statusText(), fontSize = 11, color = "on_surface/0.60", maxLines = 1 }),
    }),
    ui.label({ text = tostring(math.floor((brightnessDraft or state.brightness) + 0.5)) .. "%", fontSize = 13, fontWeight = "semibold", color = "primary" }),
  })
end

local function brightnessControl()
  return ui.column({ gap = 7 }, {
    ui.row({ align = "center" }, {
      ui.glyph({ name = "brightness", size = 15, color = "on_surface/0.65" }),
      ui.label({ text = "Яркость", fontSize = 11, color = "on_surface/0.65", flexGrow = 1 }),
      ui.label({ text = tostring(math.floor((brightnessDraft or state.brightness) + 0.5)) .. "%", fontSize = 11, color = "on_surface/0.65" }),
    }),
    ui.slider({
      min = 1,
      max = 100,
      step = 1,
      value = brightnessDraft or state.brightness,
      onChange = function(value)
        brightnessDraft = tonumber(value) or brightnessDraft or state.brightness
        render()
      end,
      onDragEnd = function(value)
        if busy then return end
        local brightness = math.floor((tonumber(value) or brightnessDraft or state.brightness) + 0.5)
        brightnessDraft = nil
        state.brightness = brightness
        render()
        command({ "brightness", tostring(brightness) }, refresh)
      end,
      enabled = not busy,
    }),
  })
end

local function colorControl()
  if state.mode ~= "solid" then return ui.box({ width = 0, height = 0 }) end
  return ui.row({ gap = 10, align = "center" }, {
    ui.box({ width = 30, height = 30, radius = 8, fill = state.color, border = "outline", borderWidth = 1 }),
    ui.label({ text = state.color, fontSize = 12, fontWeight = "semibold", flexGrow = 1 }),
    ui.button({ text = "Выбрать цвет", glyph = "palette", variant = "outline", onClick = "onPickColor", enabled = not busy }),
  })
end

render = function()
  local connectionColor = state.connected and "primary" or (state.enabled and "error" or "on_surface/0.35")
  local header = ui.row({ gap = 10, align = "center", paddingH = 16, paddingV = 14 }, {
    ui.glyph({ name = state.enabled and "bulb" or "bulb-off", size = 19, color = connectionColor }),
    ui.label({ text = "LED-лента", fontSize = 16, fontWeight = "semibold", flexGrow = 1 }),
    busy and ui.glyph({ name = "loader-2", size = 17, color = "primary" })
      or ui.box({ width = 0, height = 0 }),
    ui.toggle({ checked = state.enabled, onChange = "onPower", enabled = not busy }),
    ui.button({ glyph = "x", glyphSize = 15, variant = "ghost", onClick = "onClosePanel" }),
  })

  local children = {
    previewCard(),
    brightnessControl(),
    ui.label({ text = "Режим", fontSize = 11, color = "on_surface/0.55" }),
    ui.row({ gap = 8 }, { modeCard("music") }),
    ui.row({ gap = 8 }, { modeCard("ambient"), modeCard("solid") }),
    ui.row({ gap = 8 }, { modeCard("load"), modeCard("rainbow") }),
    colorControl(),
  }
  if state.error and state.error ~= "" then
    children[#children + 1] = ui.row({
      gap = 8, align = "center", paddingH = 10, paddingV = 8,
      radius = 10, fill = "error/0.10", border = "error/0.35", borderWidth = 1,
    }, {
      ui.glyph({ name = "alert-circle", size = 16, color = "error" }),
      ui.label({ text = state.error, fontSize = 11, color = "error", maxLines = 2, flexGrow = 1 }),
      ui.button({ text = state.enabled and "Повторить" or "Обновить", variant = "ghost",
        controlSize = "sm", onClick = "onRetry", enabled = not busy }),
    })
  end

  panel.render(ui.column({ gap = 0, flexGrow = 1 }, {
    header,
    ui.separator({}),
    ui.column({ gap = 12, paddingH = 16, paddingV = 14, flexGrow = 1 }, children),
  }))
end

local function setMode(mode)
  if busy then return end
  state.mode = mode
  state.enabled = true
  render()
  command({ "mode", mode }, refresh)
end

function onModeAmbient() setMode("ambient") end
function onModeSolid() setMode("solid") end
function onModeLoad() setMode("load") end
function onModeRainbow() setMode("rainbow") end
function onModeMusic() setMode("music") end

function onPower(value)
  if busy then return end
  local enabled = value == true or value == "true"
  state.enabled = enabled
  render()
  command({ "power", enabled and "on" or "off" }, refresh)
end

function onPickColor()
  if busy then return end
  noctalia.openColorPicker(state.color, function(color)
    if not color then return end
    state.color = color:sub(1, 7):upper()
    state.mode = "solid"
    state.enabled = true
    render()
    command({ "color", state.color }, refresh)
  end)
end

function onRetry()
  if state.enabled then
    command({ "power", "on" }, refresh)
  else
    refresh()
  end
end

function onIpc(event, payload)
  if event == "mode" and MODES[payload] then setMode(payload) end
  if event == "power" and (payload == "on" or payload == "off") then
    onPower(payload == "on")
  end
end

function onOpen()
  opened = true
  render()
  refresh()
end

function onClose()
  opened = false
  brightnessDraft = nil
end

function onClosePanel() panel.close() end

function update()
  if opened then refresh() end
end

noctalia.setUpdateInterval(1000)
