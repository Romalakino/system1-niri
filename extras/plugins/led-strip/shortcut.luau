--!nonstrict

local DIR = noctalia.pluginDir() or ""

local state = {}
local pending = false

local function render()
  local enabled = state.enabled == true
  local running = state.running == true
  shortcut.setIcon(enabled and (running and "bulb" or "alert-circle") or "bulb-off")
  shortcut.setLabel(enabled and (running and "LED-лента" or "LED: сервис остановлен") or "LED-лента")
  shortcut.setActive(enabled and running)
  shortcut.setEnabled(true)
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

function onClick()
  noctalia.togglePanel("vlad-dev/led-strip:panel")
end

update()
noctalia.setUpdateInterval(1000)
