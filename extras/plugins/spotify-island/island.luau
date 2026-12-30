--!nonstrict
-- island.luau — [[layer]] прямо под баром: Dynamic Island с текстом песни.
--
-- Анимации в 5.4.1 (API 43) делаются покадрово: translate/scale появятся только
-- в API 52, поэтому двигаются числовые пропсы (height, width, radius, padding,
-- gap, fontSize, opacity), цвет и margins самого слоя.
--
-- Что здесь:
--   * раскрытие 300 мс: высота, ширина, радиус, отступы; контент входит ступеньками;
--   * в раскрытом виде hero-размеры: обложка 40→64, название 13→17, текст 17→21;
--   * M3 wavy progress: волна акцентом на прошедшей части, точка stop-indicator;
--   * текст — целыми строками: текущая акцентом, соседние приглушены;
--   * смена строки — фиксированные слоты + кроссфейд, без рефлоу и «дёрганья» низа;
--   * клик мимо острова ловит отдельный прозрачный слой dismiss.luau.

local anim = require("./anim.luau")

local WIDTH      = tonumber(noctalia.getConfig("island_width")) or 460
local WIDTH_X    = tonumber(noctalia.getConfig("island_expanded_width")) or 560
local MARGIN     = tonumber(noctalia.getConfig("island_margin_top")) or 6
local ACCENT     = noctalia.getConfig("accent_color") or "primary"
local PROGRESS   = noctalia.getConfig("show_progress") ~= false
local SHOW_NEXT  = noctalia.getConfig("show_next_line") ~= false
local CONTROLS   = noctalia.getConfig("show_controls") ~= false
local LYRIC_SIZE = tonumber(noctalia.getConfig("lyric_font_size")) or 15
local SEEK_STEP  = tonumber(noctalia.getConfig("seek_step")) or 10
local ALWAYS     = noctalia.getConfig("island_always_expanded") == true
local BG_ALPHA   = (tonumber(noctalia.getConfig("background_opacity")) or 85) / 100
local GLOW       = noctalia.getConfig("glow") ~= false
local VIZ        = noctalia.getConfig("visualizer") ~= false
local TINT_ON    = noctalia.getConfig("ambient_tint") ~= false
local EXPAND_MS  = tonumber(noctalia.getConfig("expand_ms")) or 300
local CLOSE_DELAY = tonumber(noctalia.getConfig("collapse_delay_ms")) or 140
local LINE_MS    = tonumber(noctalia.getConfig("line_anim_ms")) or 220
local LINE_FADE  = LINE_MS
local GAP_LEAD   = 2500 -- раскрываемся за 2.5 с до следующей строки
local RADIUS_C   = tonumber(noctalia.getConfig("corner_radius")) or 14
local RADIUS_X   = tonumber(noctalia.getConfig("expanded_corner_radius")) or 14

local H_COLLAPSED = 66
local H_EXPANDED  = 288
local MINI_H      = 22   -- насколько пилюля сжимается в паузе между строками
local WIDTH_MAX   = 720  -- предел роста под длинные строки
local GLOW_PAD    = 0
local FRAME_FAST  = 16
local FRAME_SLOW  = 33

local track = noctalia.state.get("track")
local lines = noctalia.state.get("lines") or {}
local wlines = noctalia.state.get("wlines") or {}
local trackKey = nil
local widthCur, wantW, widthFrom, widthAt = WIDTH, WIDTH, WIDTH, 0
local miniCur, miniFrom, miniAt, miniTarget = 0, 0, 0, 0
local posBase = tonumber(noctalia.state.get("pos")) or 0
local posAt = tonumber(noctalia.state.get("posAt")) or 0
local posBaseAt = (posAt > 0 and posAt <= noctalia.nowMs() + 50) and posAt or noctalia.nowMs()
local localIdx = 0
local lineAt = 0
local trackFlashAt = 0
local lineFlashAt = 0
local lastRenderAt = 0
local lastHeight, lastMargin = -1, -1
local lastResizeAt = 0
local geomLogged = false

local hovered, pinned, suppress, collapseAt = false, false, false, nil
local btnHoverAt = 0
local exp, expFrom, expAt, expTarget = ALWAYS and 1 or 0, ALWAYS and 1 or 0, 0, ALWAYS and 1 or 0
local dismissShown = false

local tint, tintAt = nil, 0

noctalia.setUpdateInterval(250)

--------------------------------------------------------------------- helpers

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

local function textOf(item)
  return item and item.text or nil
end

-- Скан всей песни перед стартом: по самой длинной строке выбираем ширину.
-- Нет текста — узкая пилюля; длинные строки — чуть шире (до WIDTH_MAX).
local function scanWantWidth()
  local arr = source()
  if #arr == 0 then return WIDTH end
  local maxChars = 0
  for i = 1, #arr do
    local len = utf8.len(textOf(arr[i]) or "") or 0
    if len > maxChars then maxChars = len end
  end
  -- 0.52 em на символ + обложка, зазоры, правая колонка и паддинги.
  local need = maxChars * LYRIC_SIZE * 0.52 + 32 + 10 + 52 + 10 + 8 + 24
  return math.floor(anim.clamp(need, WIDTH, math.max(WIDTH, WIDTH_MAX)))
end

local function refreshWantWidth()
  local w = scanWantWidth()
  if w == wantW then return end
  widthFrom, widthAt, wantW = widthCur, noctalia.nowMs(), w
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

local function idxAt(arr, ms)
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

local function accentHex()
  return noctalia.getColor(ACCENT) or "#FFFFFF"
end

local function dimHex()
  return noctalia.getColor("on_surface_variant") or "#888888"
end

local function onSurfaceHex()
  return noctalia.getColor("on_surface") or "#E4E2E2"
end

local function tintK(now)
  if not (TINT_ON and tint) then return 0 end
  local k = anim.easeOut((now - tintAt) / 500)
  return k * 0.30
end

local function borderNow(now)
  local base = noctalia.getColor("outline_variant") or "#555555"
  local k = (now - trackFlashAt) / 600
  if k < 1 then
    local pulse = 1 - math.abs(2 * k - 1)
    base = anim.blend(base, accentHex(), pulse * 0.85)
  end
  local lk = (now - lineFlashAt) / 520
  if lk < 1 then
    local pulse = 1 - lk
    base = anim.blend(base, accentHex(), pulse * 0.45)
  end
  local tk = tintK(now)
  if tk > 0 then base = anim.blend(base, tint, tk) end
  return base
end

local function stage(expNow, from, to)
  return anim.easeOut(anim.clamp((expNow - from) / (to - from), 0, 1))
end

-- В этом билде 8-значный hex — это #RRGGBBAA. Альфа-суффикс у `fill`
-- (`surface_container/0.92`) игнорируется, поэтому прозрачность задаём байтом.
local function withAlpha(hex, a)
  local h = tostring(hex or "#1A1C20"):gsub("#", "")
  h = h:sub(1, 6)
  if #h ~= 6 then h = "1A1C20" end
  return string.format("#%s%02X", h, math.floor(anim.clamp(a, 0, 1) * 255 + 0.5))
end

--------------------------------------------------------------------- state machine

local function wantExpanded()
  return ALWAYS or pinned or (hovered and not suppress)
end

local function retarget()
  local want = wantExpanded() and 1 or 0
  if want == expTarget then return end
  expTarget = want
  expFrom = exp
  expAt = noctalia.nowMs()
end

local function collapseNow()
  pinned = false
  suppress = true
  hovered = false
  collapseAt = nil
  retarget()
end

local function stepExpand(now)
  if exp == expTarget then return end
  local k = anim.easeOutCubic((now - expAt) / EXPAND_MS)
  exp = anim.lerp(expFrom, expTarget, k)
  if math.abs(exp - expTarget) < 0.002 then exp = expTarget end
end

local function syncDismiss(on)
  if on == dismissShown then return end
  dismissShown = on
  if on then
    noctalia.layer.show("dismiss")
  else
    noctalia.layer.hide("dismiss")
  end
end

-- Любой hovered-ребёнок (ореол, пилюля, кнопка) считает остров «внутри»:
-- при переходе между ними родитель получает "false", но это не уход курсора.
local function insideNow(now)
  hovered = true
  suppress = false
  collapseAt = nil
  retarget()
end

local function leftIsland(now, delay)
  suppress = false
  if not ALWAYS and not pinned then collapseAt = now + delay end
end

local function onHoverState(state)
  local now = noctalia.nowMs()
  if state == "true" then
    insideNow(now)
  else
    leftIsland(now, exp > 0.5 and math.max(CLOSE_DELAY, 700) or CLOSE_DELAY)
  end
end

local function onBodyClick()
  if ALWAYS then return end
  if pinned then
    collapseNow()
  else
    pinned = true
    suppress = false
    collapseAt = nil
    retarget()
  end
end

--------------------------------------------------------------------- pieces

local function cover(size, radius)
  if track and track.artPath and noctalia.fileExists(track.artPath) then
    return ui.image({ path = track.artPath, width = size, height = size, radius = radius, fit = "cover" })
  end
  return ui.column({
    width = size, height = size, radius = radius, fill = "surface_container_high",
    align = "center", justify = "center",
  }, {
    ui.glyph({ name = "music", size = math.floor(size * 0.45), color = "on_surface_variant" }),
  })
end

-- Material 3 Expressive wavy linear indicator (spec): толщина 4 dp, волна
-- активной части — амплитуда 3 dp и длина 40 dp, трек остаётся ПЛОСКИМ,
-- между активной частью и треком зазор 4 dp, в конце точка 4 dp.
local function waveValues(w, now, amp, step)
  step = step or 3
  local n = math.max(8, math.floor(w / step))
  local out = {}
  local phase = now / 850 -- ~1 длина волны в секунду, как в Compose
  for i = 0, n do
    local x = i * step
    out[i + 1] = anim.clamp(0.5 + amp * math.sin((x / 40) * 2 * math.pi + phase), 0.02, 0.98)
  end
  return out
end

local function waveBar(value, width, height, dot, now, amp)
  width = math.floor(width)
  height = math.max(8, math.floor(height))
  amp = amp or 0
  local p = anim.clamp(value, 0, 1)

  local dotW = dot and 4 or 0
  local trackW = math.max(0, width - dotW)
  -- Волна остаётся видимой почти всю дорогу и сглаживается только у 100 %.
  local waveAmp = amp * anim.clamp((1 - p) / 0.05, 0, 1)
  local gapW = (waveAmp > 0.01 and p < 0.98) and 4 or 0
  local activeW = math.floor((trackW - gapW) * p + 0.5)
  local restW = trackW - gapW - activeW
  if restW < 0 then restW = 0; activeW = trackW end

  local kids = {}
  if activeW >= 4 then
    if waveAmp > 0.01 then
      kids[#kids + 1] = ui.graph({
        values = waveValues(activeW, now, waveAmp), width = activeW, height = height,
        color = accentHex(), lineWidth = 4, fillOpacity = 0,
      })
    else
      kids[#kids + 1] = ui.box({
        width = activeW, height = 4, radius = 2, fill = accentHex(),
      })
    end
  end
  if gapW > 0 then
    kids[#kids + 1] = ui.box({ width = gapW, height = 1, fill = "#00000000" })
  end
  if restW >= 4 then
    kids[#kids + 1] = ui.box({
      width = restW, height = 4, radius = 2, fill = withAlpha(dimHex(), 0.45),
    })
  end
  if dot then
    kids[#kids + 1] = ui.box({
      width = dotW, height = dotW, radius = 2, fill = withAlpha(onSurfaceHex(), 0.7),
    })
  end
  return ui.row({ gap = 0, align = "center", height = height, minWidth = width, fill = "#00000000" }, kids)
end

local function lyricNode(item, size, maxPx, accent, lines, mix)
  local text = textOf(item) or ""
  if text == "" then return nil end
  local color = withAlpha(onSurfaceHex(), 0.72)
  if accent then
    -- Акцент в M3-палитре бывает серо-голубым, поэтому текущую строку
    -- делаем почти белой (on_surface) с лёгким акцентным оттенком.
    color = anim.blend(onSurfaceHex(), "#FFFFFF", 0.8)
  end
  return ui.label({
    text = ellipsis(text, 200),
    fontSize = size,
    fontWeight = accent and "semibold" or "regular",
    color = color,
    maxLines = lines or 1,
    maxWidth = maxPx,
  })
end

local function control(glyph, argv, tip, primary, subtle, expNow)
  local grow = stage(expNow, 0.15, 0.7)
  local size = math.floor(anim.lerp(40, 44, expNow) + 0.5)
  local glyphSize = primary and 19 or 16
  return ui.button({
    glyph = glyph,
    glyphSize = math.floor(anim.lerp(6, glyphSize, grow) + 0.5),
    variant = primary and "primary" or (subtle and "ghost" or "default"),
    width = math.floor(anim.lerp(0, primary and size or (size - 6), grow) + 0.5),
    height = math.floor(anim.lerp(0, primary and size or (size - 6), grow) + 0.5),
    opacity = grow,
    tooltip = tip,
    onHover = function(state)
      local now = noctalia.nowMs()
      if state == "true" then
        btnHoverAt = now
        insideNow(now)
      else
        -- Курсор ушёл с кнопки: если он остался на пилюле, её onHover вернёт
        -- hovered = true в этом же такте и отменит сворачивание.
        leftIsland(now, math.max(CLOSE_DELAY, 500))
      end
    end,
    onClick = function() noctalia.runAsync(argv) end,
  })
end

local function controlsRow(expNow)
  local seek = tostring(SEEK_STEP)
  local items = {
    control("chevron-left", { "playerctl", "--player=spotify", "position", seek .. "-" }, "-" .. seek .. "s", false, true, expNow),
    control("player-skip-back-filled", { "playerctl", "--player=spotify", "previous" }, noctalia.tr("island.prev"), false, false, expNow),
    control(playing() and "player-pause-filled" or "player-play-filled", { "playerctl", "--player=spotify", "play-pause" },
      noctalia.tr("island.play_pause"), true, false, expNow),
    control("player-skip-forward-filled", { "playerctl", "--player=spotify", "next" }, noctalia.tr("island.next"), false, false, expNow),
    control("chevron-right", { "playerctl", "--player=spotify", "position", seek .. "+" }, "+" .. seek .. "s", false, true, expNow),
  }
  return ui.row({
    gap = 12, justify = "center", align = "center", minWidth = WIDTH_X - 36, fill = "#00000000",
  }, items)
end

--------------------------------------------------------------------- layout

local function compactTrack(value, width, height)
  local w = math.floor(width)
  local h = math.max(2, math.floor(height))
  local activeW = math.floor(w * anim.clamp(value, 0, 1) + 0.5)
  local restW = w - activeW
  local kids = {}
  if activeW > 0 then
    kids[#kids + 1] = ui.box({ width = activeW, height = h, radius = 1, fill = accentHex() })
  end
  if restW > 0 then
    kids[#kids + 1] = ui.box({ width = restW, height = h, radius = 1, fill = withAlpha(onSurfaceHex(), 0.22) })
  end
  return ui.row({ gap = 0, align = "center", height = h, minWidth = w, fill = "#00000000" }, kids)
end

local function compactBlock(current, following, pos, now, width, progress, mini, miniTarget)
  mini = mini or 0
  miniTarget = miniTarget or 0
  -- Ширина колонки фиксирована: spacer иначе сжимает текст до многоточия.
  local rightW = 52
  local textW = math.max(120, math.floor(width) - 32 - 10 - rightW - 10 - 8)
  -- Ролл: старая верхняя строка сжимается и растворяется, а нижняя в это
  -- время физически поднимается на её место (её позиция задаёт высота ghost).
  local k = anim.easeOutCubic((now - lineAt) / LINE_MS)
  local curSize = anim.lerp(LYRIC_SIZE - 2, LYRIC_SIZE, anim.clamp(k / 0.8, 0, 1))
  local lyric = lyricNode(current, curSize, textW, true, 1, 1)
  if not lyric then
    lyric = ui.label({
      text = ellipsis(track.artist, 60), fontSize = LYRIC_SIZE,
      color = "on_surface_variant", maxLines = 1,
    })
  end

  -- Нижняя строка стартует на один слот ниже и поднимается наверх;
  -- спейсер схлопывается, поэтому движение реальное, а не появление.
  local col = {
    ui.box({ width = 1, height = math.floor(18 * (1 - k) + 0.5), fill = "#00000000" }),
  }
  col[#col + 1] = lyric or ui.label({ text = "", fontSize = LYRIC_SIZE })
  if SHOW_NEXT and following and miniTarget < 1 then
    col[#col + 1] = ui.label({
      text = ellipsis(textOf(following) or "", 80),
      fontSize = math.max(10, LYRIC_SIZE - 2),
      color = withAlpha(dimHex(), 0.8),
      maxLines = 1,
      maxWidth = textW,
      opacity = anim.clamp((k - 0.2) / 0.5, 0, 1),
    })
  end

  -- В компакте прогресс не рисуем: волна живёт только в раскрытом острове.
  return ui.column({ key = "collapsed", minWidth = math.floor(width) }, {
    ui.row({ gap = 10, align = "center", minWidth = math.floor(width), fill = "#00000000" }, {
      cover(math.floor(anim.lerp(32, 26, mini) + 0.5), 10),
      ui.column({ height = 36, gap = 0, justify = "start", width = textW, fill = "#00000000" }, col),
      ui.spacer({ flexGrow = 1 }),
      -- Справа: время и тонкая полоска-трек под ним, чтобы не занимать строки.
      ui.column({ gap = 4, justify = "center", align = "end", width = rightW, fill = "#00000000" }, {
        ui.label({
          text = clock(pos), fontSize = 10, color = withAlpha(dimHex(), 0.85),
          width = rightW, textAlign = "end",
        }),
        compactTrack(progress, rightW, 3),
      }),
    }),
  })
end

local function lyricWindow(arr, idx, now, inner, expNow)
  local k = anim.easeOutCubic((now - lineAt) / LINE_FADE)
  local size = anim.lerp(17, 21, expNow) - 2.5 * (1 - k)
  local small = math.floor(anim.lerp(11, 13, expNow) + 0.5)
  local rows = {}

  rows[#rows + 1] = ui.column({ minHeight = 20, justify = "center", fill = "#00000000" }, {
    ui.label({
      text = ellipsis(textOf(arr[idx - 1]) or "", 90),
      fontSize = small,
      color = withAlpha(dimHex(), 0.5),
      maxLines = 1,
      maxWidth = inner,
      opacity = 0.9 - 0.4 * k,
    }),
  })

  local current = lyricNode(arr[idx], size, inner, true, 2, 1)
  rows[#rows + 1] = ui.column({
    key = "current", minHeight = 48, justify = "center", fill = "#00000000",
    opacity = 0.2 + 0.8 * k,
  }, {
    current or ui.label({ text = "", fontSize = size }),
  })

  rows[#rows + 1] = ui.column({ minHeight = 20, justify = "center", fill = "#00000000" }, {
    ui.label({
      text = ellipsis(textOf(arr[idx + 1]) or "", 90),
      fontSize = small,
      color = withAlpha(dimHex(), 0.82),
      maxLines = 1,
      maxWidth = inner,
      opacity = 0.15 + 0.85 * k,
    }),
  })

  return ui.column({
    key = "lyrics", gap = 2, minWidth = inner, fill = "#00000000",
    opacity = stage(expNow, 0.3, 0.9),
  }, rows)
end

local function expandedBlock(arr, idx, pos, lenMs, now, inner, expNow, progress)
  local headerA = stage(expNow, 0, 0.5)
  local coverSize = math.floor(anim.lerp(40, 64, expNow) + 0.5)
  local titleSize = math.floor(anim.lerp(13, 17, expNow) + 0.5)
  local artistSize = math.floor(anim.lerp(10, 12, expNow) + 0.5)

  local colW = math.max(120, inner - coverSize - 12 - 104 - 12)
  local header = ui.row({
    gap = 12, align = "center", minWidth = inner, fill = "#00000000", opacity = headerA,
  }, {
    cover(coverSize, math.floor(coverSize * 0.28)),
    ui.column({
      gap = 2, justify = "center", width = colW,
      fill = "#00000000",
    }, {
      ui.label({
        text = ellipsis(track.title, 40), fontSize = titleSize, fontWeight = "semibold",
        color = "on_surface", maxLines = 1, maxWidth = colW,
      }),
      ui.label({
        text = ellipsis(track.artist, 40), fontSize = artistSize,
        color = withAlpha(dimHex(), 0.85), maxLines = 1, maxWidth = colW,
      }),
    }),
    ui.spacer({ flexGrow = 1 }),
    ui.label({
      text = clock(pos) .. " / " .. clock(lenMs),
      fontSize = math.floor(anim.lerp(10, 11, expNow) + 0.5),
      color = withAlpha(dimHex(), 0.8),
    }),
  })

  local children = { header }
  if CONTROLS then children[#children + 1] = controlsRow(expNow) end
  children[#children + 1] = ui.box({ width = 1, height = 6, fill = "#00000000" })
  children[#children + 1] = lyricWindow(arr, idx, now, inner, expNow)

  if PROGRESS and lenMs > 0 then
    local waveH = math.floor(anim.lerp(VIZ and 14 or 4, VIZ and 18 or 4, expNow) + 0.5)
    children[#children + 1] = ui.column({ minWidth = inner, fill = "#00000000", opacity = stage(expNow, 0.4, 0.9) }, {
      waveBar(progress, inner, waveH, true, now, VIZ and 0.18 or 0),
    })
  end

  return ui.column({ key = "expanded", gap = math.floor(anim.lerp(7, 9, expNow) + 0.5), minWidth = inner }, children)
end

--------------------------------------------------------------------- render

function render()
  local now = noctalia.nowMs()
  stepExpand(now)

  -- Плавная динамическая ширина из скана песни.
  widthCur = anim.lerp(widthFrom, wantW, anim.easeOut((now - widthAt) / 280))

  -- Пауза между строками (инструментал): компакт тихо сжимается и потом
  -- раскрывается обратно к следующей строке.
  local pos = currentPos()
  local arr = source()
  local gap = 0
  if #arr > 0 and exp < 0.15 and not hovered then
    local i = idxAt(arr, pos)
    if i == 0 then
      -- Текст ещё не начался: маленькая пилюля до подхода первой строки.
      local first = startOf(arr[1])
      if first > 0 and first - pos > GAP_LEAD then gap = 1 end
    else
      local t1 = tonumber(arr[i].t1) or 0
      if t1 > 0 and pos > t1 + 150 then
        local nxt = startOf(arr[i + 1])
        if nxt == 0 then
          gap = 1 -- текст закончился — остаёмся маленькими до конца трека
        elseif nxt - pos > GAP_LEAD then
          gap = 1
        end
      end
    end
  end
  if gap ~= miniTarget then
    miniFrom, miniAt, miniTarget = miniCur, now, gap
  end
  miniCur = anim.lerp(miniFrom, miniTarget, anim.easeOut((now - miniAt) / 320))

  local baseH = anim.lerp(H_COLLAPSED, H_EXPANDED, exp) - miniCur * MINI_H
  local hLayer = math.floor(baseH + GLOW_PAD * 2 + 0.5)
  local top = math.floor(MARGIN - GLOW_PAD)

  if hLayer ~= lastHeight or top ~= lastMargin then
    lastHeight, lastMargin = hLayer, top
    lastResizeAt = now
    if not geomLogged then
      geomLogged = true
      noctalia.log(string.format("island geometry margin=%d top=%d h=%d", MARGIN, top, hLayer))
    end
    noctalia.layer.configure("island", {
      height = hLayer,
      margins = { top = top, left = 0, right = 0, bottom = 0 },
    })
  end

  syncDismiss((not ALWAYS) and exp > 0.03)

  local expandedW = math.max(WIDTH_X, widthCur)
  -- В паузах пилюля становится и ниже, и уже; к следующей строке плавно растёт.
  local gapW = math.min(widthCur, 360)
  local compactW = anim.lerp(widthCur, gapW, miniCur)
  local width = anim.lerp(compactW, expandedW, exp)
  local padH = math.floor(anim.lerp(12, 18, exp) + 0.5)
  local padV = math.floor(anim.lerp(8, 12, exp) + 0.5)
  local radius = math.floor(anim.lerp(RADIUS_C, RADIUS_X, exp) + 0.5)
  local gapv = math.floor(anim.lerp(6, 10, exp) + 0.5)
  local inner = math.floor(width) - padH * 2


  local idle = not track or track.title == nil or track.title == ""

  local function shell(children)
    local pillFill = withAlpha(noctalia.getColor("surface_container") or "#1A1C20", BG_ALPHA)
    if idle then
      pillFill = withAlpha(noctalia.getColor("surface_container_high") or "#23262B", 0.94)
    end
    return ui.column({
      minWidth = math.floor(width),
      minHeight = math.floor(baseH),
      radius = radius,
      fill = "#00000000",
      onHover = onHoverState,
      onClick = onBodyClick,
    }, {
      ui.column({
        key = "pill",
        minWidth = math.floor(width),
        minHeight = math.max(0, math.floor(baseH) - padV * 2),
        radius = radius,
        fill = pillFill,
        border = idle and (noctalia.getColor("outline_variant") or "#555555")
          or (GLOW and borderNow(now) or (noctalia.getColor("outline_variant") or "#555555")),
        borderWidth = 1,
        paddingH = padH,
        paddingV = padV,
        gap = gapv,
        onHover = onHoverState,
      }, children),
    })
  end

  if idle then
    layer.render(shell({}))
    return
  end

  local lenMs = tonumber(track.lenMs) or 0

  local idx = idxAt(arr, pos)
  if idx ~= localIdx then
    localIdx = idx
    lineAt = now
    lineFlashAt = now
  end

  local current = arr[idx]
  local following = arr[idx + 1]

  -- Пустые строки в тексте не оставляют остров без слов (но на интро,
  -- когда текущей строки ещё нет, вперёд не прыгаем).
  if idx > 0 and (textOf(current) or "") == "" and following then
    idx = idx + 1
    current = arr[idx]
    following = arr[idx + 1]
  end

  local progress = (lenMs > 0) and anim.clamp(pos / lenMs, 0, 1) or 0
  local children = {}

  if exp < 0.6 then
    children[#children + 1] = ui.column({ opacity = anim.clamp(1 - exp / 0.6, 0, 1) }, {
      compactBlock(current, following, pos, now, math.floor(width) - padH * 2, progress, miniCur, miniTarget),
    })
  end
  if exp > 0.02 then
    children[#children + 1] = expandedBlock(arr, idx, pos, lenMs, now, inner, exp, progress)
  end

  layer.render(shell(children))
end

--------------------------------------------------------------------- state

noctalia.state.watch("track", function(v)
  local wasPlaying = playing()
  -- Сброс индекса только при реальной смене трека: иначе пауза/статус
  -- перезапускали ролл строки и оставляли «призрак» на экране.
  local key = v and ((v.id and tostring(v.id)) or ((v.title or "") .. "|" .. (v.artist or ""))) or nil
  local changed = key ~= trackKey
  trackKey = key
  track = v
  if changed then localIdx = -1 end
  refreshWantWidth()
  if not v then return render() end
  if not wasPlaying and v.status == "Playing" then
    posBaseAt = noctalia.nowMs()
  end
  trackFlashAt = noctalia.nowMs()

  if TINT_ON and v.artPath and noctalia.fileExists(v.artPath) then
    noctalia.runAsync({ "magick", v.artPath, "-resize", "1x1!", "txt:-" }, function(r)
      if r.exitCode ~= 0 then return end
      local hex = tostring(r.stdout or ""):match("#(%x%x%x%x%x%x)")
      if hex then
        tint = "#" .. hex:upper()
        tintAt = noctalia.nowMs()
        render()
      end
    end)
  end
  render()
end)

noctalia.state.watch("lines", function(v)
  lines = v or {}
  localIdx = -1
  refreshWantWidth()
  render()
end)

noctalia.state.watch("wlines", function(v)
  wlines = v or {}
  localIdx = -1
  refreshWantWidth()
  render()
end)

noctalia.state.watch("pos", function(v)
  posBase = tonumber(v) or 0
  local now = noctalia.nowMs()
  posBaseAt = (posAt > 0 and posAt <= now + 50) and posAt or now
end)

noctalia.state.watch("posAt", function(v)
  posAt = tonumber(v) or 0
  local now = noctalia.nowMs()
  if posAt > 0 and posAt <= now + 50 then posBaseAt = posAt end
end)

noctalia.state.watch("island_close", function()
  collapseNow()
end)

--------------------------------------------------------------------- ticks

function update()
  render()
end

function onFrameTick(_deltaMs)
  local now = noctalia.nowMs()

  if collapseAt and now >= collapseAt then
    -- Не сворачиваемся, пока поверхность только что меняла размер или курсор
    -- на кнопке: иначе раскрытие/сжатие под курсором даёт дёрганье.
    local resizing = now - lastResizeAt < 350
    local onButton = now - btnHoverAt < 600
    if exp < 0.95 or resizing or onButton then
      collapseAt = now + 120
    else
      hovered = false
      collapseAt = nil
      retarget()
    end
  end

  local animating = exp ~= expTarget or (now - lineAt) < LINE_FADE or miniCur ~= miniTarget
  local frame = animating and FRAME_FAST or FRAME_SLOW
  if now - lastRenderAt < frame then return end
  if not animating and not (track and playing()) then return end

  lastRenderAt = now
  render()
end

refreshWantWidth()
layer.setNeedsFrameTick(true)
