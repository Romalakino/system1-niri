--!nonstrict
-- tile.luau — [[widget]] в баре. Показывает текущую строку (или название),
-- по клику переключает Dynamic Island, колесо — громкость плеера.

local SHOW_LYRICS = noctalia.getConfig("tile_show_lyrics") ~= false
local ACCENT = noctalia.getConfig("accent_color") or "primary"

-- Роль резолвится на каждой перерисовке, чтобы плитка жила вместе с палитрой.
local function accent()
  return noctalia.getColor(ACCENT) or ACCENT
end

local track = noctalia.state.get("track")
local lines = noctalia.state.get("lines") or {}
local wlines = noctalia.state.get("wlines") or {}
local idx = tonumber(noctalia.state.get("idx")) or 0
local vertical = false
local tooltipShown = false

local function ellipsis(s, n)
  s = tostring(s or "")
  local len = utf8.len(s)
  if len and len > n then
    local cut = utf8.offset(s, n)
    if cut then return s:sub(1, cut - 1) .. "…" end
  end
  return s
end

local function currentLine()
  local source = #wlines > 0 and wlines or lines
  if idx >= 1 and idx <= #source then return source[idx].text end
  return nil
end

local function setTooltip(text)
  barWidget.setTooltip(text)
  tooltipShown = true
end

local function toggleIsland()
  noctalia.state.set("toggle", (noctalia.state.get("toggle") or 0) + 1)
end

local function render()
  vertical = barWidget.isVertical()

  if not track or track.title == nil or track.title == "" then
    barWidget.render(ui.row({ align = "center" }, {
      ui.glyph({ name = "music-off", color = "on_surface_variant" }),
    }))
    if tooltipShown then
      barWidget.clearTooltip()
      tooltipShown = false
    end
    return
  end

  local line = SHOW_LYRICS and currentLine() or nil
  local label = line and ellipsis(line, 28) or ellipsis(track.title, 28)

  if vertical then
    barWidget.render(ui.column({ align = "center" }, {
      ui.glyph({ name = "music", color = accent() }),
    }))
  else
    barWidget.render(ui.row({ gap = 6, align = "center" }, {
      ui.glyph({ name = "music", color = accent() }),
      ui.label({ text = label, maxLines = 1 }),
    }))
  end

  local tip = tostring(track.title) .. " — " .. tostring(track.artist)
  if line then tip = tip .. "\n" .. line end
  setTooltip(tip .. "\nЛКМ — остров, колесо — громкость")
end

noctalia.state.watch("track", function(v) track = v; render() end)
noctalia.state.watch("lines", function(v) lines = v or {}; render() end)
noctalia.state.watch("wlines", function(v) wlines = v or {}; render() end)
noctalia.state.watch("idx", function(v) idx = tonumber(v) or 0; render() end)

function update()
  render()
end

function onClick()
  toggleIsland()
end

function onScroll(axis, steps)
  local delta = steps > 0 and "0.05+" or "0.05-"
  noctalia.runAsync({ "playerctl", "--player=spotify", "volume", delta })
end
