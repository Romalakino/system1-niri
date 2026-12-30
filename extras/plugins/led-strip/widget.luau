--!nonstrict

local DIR = noctalia.pluginDir() or ""
local PANEL = "vlad-dev/led-strip:panel"

local labels = {
  ambient = "Экран",
  solid = "Цвет",
  load = "CPU",
  rainbow = "Радуга",
  music = "Музыка",
}

local state = {}
local pending = false

local function render()
  local value = state
  local enabled = value.enabled == true
  local running = value.running == true
  local connected = running and value.connected == true
  local mode = value.mode or "ambient"
  local label = labels[mode] or "LED"

  barWidget.setGlyph(enabled and "bulb" or "bulb-off")
  barWidget.setColor(enabled and (connected and "primary" or "error") or "on_surface_variant")
  if enabled and connected and type(value.current) == "string" then
    barWidget.setGlyphColor(value.current)
  else
    barWidget.setGlyphColor("on_surface_variant")
  end
  if mode == "load" and enabled then
    label = label .. " " .. tostring(value.cpu or 0) .. "%"
  end
  if enabled and not running then label = "Сервис остановлен" end
  barWidget.setText("LED · " .. label)
  local status = not enabled and "LED-лента выключена"
    or (not running and "Сервис LED-ленты остановлен")
    or (connected and "LED-лента подключена" or "Подключение к LED-ленте…")
  if value.error and value.error ~= "" then status = "Ошибка: " .. tostring(value.error) end
  barWidget.setTooltip(status .. "\nПКМ — питание")
end

function onClick()
  noctalia.togglePanel(PANEL)
end

function update()
  if pending then return end
  pending = true
  noctalia.runAsync({ DIR .. "/ledctl", "status" }, function(result)
    pending = false
    if result and result.exitCode == 0 then
      local ok, value = pcall(noctalia.json.decode, result.stdout or "")
      if ok and value then state = value end
    end
    render()
  end)
end

function onRightClick()
  noctalia.runAsync({ DIR .. "/ledctl", "power", "toggle" }, update)
end

noctalia.setUpdateInterval(1000)
