--!nonstrict
-- desktop.luau — [[desktop_widget]] на рабочем столе.
--
-- Название трека — мелким и приглушённым сверху, главное здесь текст: окно из
-- нескольких строк, текущая крупнее и акцентом. Цвета — роли палитры Noctalia,
-- резолвятся на каждом кадре, поэтому виджет перекрашивается вместе с обоями.

local anim = require("./anim.luau")

local LINES    = tonumber(noctalia.getConfig("desktop_lines")) or 3
local FONT     = tonumber(noctalia.getConfig("desktop_font_size")) or 17
local PROGRESS = noctalia.getConfig("show_progress") ~= false
local ACCENT   = noctalia.getConfig("accent_color") or "primary"
local ART      = tonumber(noctalia.getConfig("art_size")) or 96

local FRAME_MS = 40

local track, lines, wlines, plain = nil, {}, {}, ""
local posBase, posBaseAt = 0, 0
local localIdx = 0
local lineFadeAt = 0
local lastRenderAt = 0

noctalia.setUpdateInterval(250)

local function ellipsis(s, n)
  s = tostring(s or "")
  local len = utf8.len(s)
  if len and len > n then
    local cut = utf8.offset(s, n)
    if cut then return s:sub(1, cut - 1) .. "…" end
  end
  return s
end

local function clock(ms)
  local total = math.floor((tonumber(ms) or 0) / 1000)
  return string.format("%d:%02d", math.floor(total / 60), total % 60)
end

local function source()
  if #wlines > 0 then return wlines end
  return lines
end

local function startOf(item)
  return tonumber(item and (item.t0 or item.t)) or 0
end

local function playing()
  return track ~= nil and track.status == "Playing"
end

local function currentPos()
  if not track then return 0 end
  if playing() then
    local p = posBase + (noctalia.nowMs() - posBaseAt)
    if p < 0 then return 0 end
    return p
  end
  return posBase
end

local function idxAt(ms)
  local arr = source()
  local lo, hi, best = 1, #arr, 0
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if startOf(arr[mid]) <= ms then
      best = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return best
end

local function accent()
  return noctalia.getColor(ACCENT) or ACCENT
end

local function plainLines()
  local out = {}
  for line in tostring(plain or ""):gmatch("[^\r\n]+") do
    line = noctalia.string.trim(line)
    if line ~= "" then out[#out + 1] = line end
  end
  return out
end

local function windowIndices(total, idx)
  local out = {}
  if total == 0 then return out end
  local first = math.max(1, idx - 1)
  local last = math.min(total, first + LINES - 1)
  for i = first, last do out[#out + 1] = i end
  return out
end

local function header()
  local children = {}
  if track.artPath and noctalia.fileExists(track.artPath) then
    table.insert(children, ui.image({
      path = track.artPath, width = ART, height = ART, radius = 16, fit = "cover",
    }))
  end
  table.insert(children, ui.column({ gap = 2, justify = "center", flexGrow = 1 }, {
    ui.label({
      text = ellipsis(track.title, 44), fontSize = math.max(11, FONT - 4),
      color = "on_surface_variant", maxLines = 1,
    }),
    ui.label({
      text = ellipsis(track.artist, 48), fontSize = math.max(10, FONT - 6),
      color = "on_surface_variant/0.7", maxLines = 1,
    }),
  }))
  return ui.row({ gap = 14, align = "center" }, children)
end

function render()
  if not track or track.title == nil or track.title == "" then
    desktopWidget.render(ui.column({ minWidth = 260, gap = 6 }, {
      ui.label({
        text = noctalia.tr("desktop.idle"),
        fontSize = FONT, color = "on_surface_variant", maxLines = 1,
      }),
    }))
    return
  end

  local pos = currentPos()
  local lenMs = tonumber(track.lenMs) or 0
  local idx = idxAt(pos)
  if idx ~= localIdx then
    localIdx = idx
    lineFadeAt = noctalia.nowMs()
  end

  local arr = source()
  local children = { header() }
  local fallback = #arr > 0 and {} or plainLines()

  if #arr > 0 then
    for _, i in ipairs(windowIndices(#arr, idx)) do
      local item = arr[i]
      local active = (i == idx)
      local fade = active and (0.45 + 0.55 * anim.easeOut((noctalia.nowMs() - lineFadeAt) / 220)) or 1
      table.insert(children, ui.label({
        text = ellipsis(item.text, 76),
        fontSize = active and FONT + 3 or FONT - 3,
        fontWeight = active and "semibold" or "normal",
        color = active and accent() or "on_surface_variant/0.8",
        opacity = fade,
        maxLines = 2,
      }))
    end
  elseif #fallback > 0 then
    for i = 1, math.min(#fallback, LINES) do
      table.insert(children, ui.label({
        text = ellipsis(fallback[i], 76),
        fontSize = FONT - 3, color = "on_surface_variant/0.8", maxLines = 1,
      }))
    end
  else
    table.insert(children, ui.label({
      text = noctalia.tr("desktop.no_lyrics"),
      fontSize = FONT - 4, color = "on_surface_variant", maxLines = 1,
    }))
  end

  local ended = lenMs > 0 and pos > lenMs
  if PROGRESS and lenMs > 0 then
    table.insert(children, ui.row({ gap = 10, align = "center", minWidth = 340 }, {
      ui.progress({
        progress = math.max(0, math.min(1, pos / lenMs)),
        fill = accent(), track = "surface_container/0.55",
        width = 300, height = 3, radius = 2,
      }),
      ui.label({
        text = ended and clock(pos) or (clock(pos) .. " / " .. clock(lenMs)),
        fontSize = math.max(9, FONT - 8), color = "on_surface_variant/0.8",
      }),
    }))
  end

  desktopWidget.render(ui.column({ gap = 8, minWidth = 340 }, children))
end

noctalia.state.watch("track", function(v)
  local wasPlaying = playing()
  track = v
  if not v then return render() end
  if not wasPlaying and v.status == "Playing" then
    posBaseAt = noctalia.nowMs()
  end
  render()
end)

noctalia.state.watch("lines", function(v)
  lines = v or {}
  localIdx = -1
  lineFadeAt = noctalia.nowMs()
  render()
end)

noctalia.state.watch("wlines", function(v)
  wlines = v or {}
  localIdx = -1
  lineFadeAt = noctalia.nowMs()
  render()
end)

noctalia.state.watch("plain", function(v)
  plain = v or ""
  render()
end)

noctalia.state.watch("pos", function(v)
  posBase = tonumber(v) or 0
  posBaseAt = noctalia.nowMs()
end)

function update()
  desktopWidget.setWantsSecondTicks(true)
  render()
end

function onFrameTick(_deltaMs)
  local now = noctalia.nowMs()
  if now - lastRenderAt < FRAME_MS then return end
  lastRenderAt = now
  if track and playing() then
    render()
  end
end

desktopWidget.setNeedsFrameTick(true)
