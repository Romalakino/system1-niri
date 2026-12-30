--!nonstrict
-- service.luau — единственный источник правды для остальных входов.
--
--   playerctl metadata --follow   поток MPRIS-событий (трек, статус, обложка)
--   playerctl position            анкер позиции, дальше интерполяция по nowMs()
--   LRCLIB                        синхронизированный текст: /api/get, затем
--                                 /api/search по track_name+artist_name
--                                 (q= у LRCLIB почти всегда пустой), затем по
--                                 очищенному названию без "- ... Remix"
--   noctalia.state                публикация состояния для island/tile/desktop
--
-- Позиция не опрашивается на каждом тике: между событиями она считается как
-- anchor + (now - anchorAt) и периодически сверяется с плеером. В длину трека
-- она НЕ зажимается: MPRIS иногда отдаёт длину короче реальной, и тогда текст
-- «замерзал» на последней строке, пока музыка играла дальше.

local lrc = require("./lrc.luau")

local PROVIDER      = noctalia.getConfig("lyrics_provider") or "lrclib"
local POLL_MS       = tonumber(noctalia.getConfig("poll_ms")) or 250
local HIDE_PAUSED   = noctalia.getConfig("hide_when_paused") == true
local SHOW_ON_START = noctalia.getConfig("show_island_on_start") ~= false

local DATA_DIR  = noctalia.pluginDataDir() or "/tmp"
local CACHE_DIR = DATA_DIR .. "/cache"
noctalia.mkdirAll(CACHE_DIR)

noctalia.setUpdateInterval(POLL_MS)

local SEP = "\t"
local PLAYER = "spotify"
local CMD = "playerctl --player=" .. PLAYER .. " metadata --follow --format '"
  .. "{{playerName}}" .. SEP
  .. "{{status}}" .. SEP
  .. "{{xesam:title}}" .. SEP
  .. "{{xesam:artist}}" .. SEP
  .. "{{xesam:album}}" .. SEP
  .. "{{mpris:length}}" .. SEP
  .. "{{mpris:artUrl}}" .. SEP
  .. "{{position}}" .. SEP
  .. "{{mpris:trackid}}"
  .. "'"

local BRIDGE_PATH = CACHE_DIR .. "/spotify-lyrics.json"
local PLAYBACK_PATH = CACHE_DIR .. "/spotify-playback.json"

local track = nil          -- { id, title, artist, album, lenMs, art, artPath, status, spotifyId }
local lines = {}           -- синхронизированные строки из lrc.parse
local wlines = {}          -- строки из Spotify (color-lyrics) со словами
local bridgeLoaded = false
local plain = ""           -- текст без таймингов, если synced нет
local posAnchorMs = 0
local posAnchorAt = 0
local bridgeClockAt = 0
local lastPos = 0
local lastIdx = -1
local lyricsToken = 0
local artToken = 0
local ticks = 0
local userHidden = not SHOW_ON_START
local islandShown = false

--------------------------------------------------------------------- utils

local function hash(s)
  local h = 5381
  for i = 1, #s do
    h = (h * 33 + s:byte(i)) % 4294967296
  end
  return string.format("%x", h)
end

local function urlencode(s)
  return (tostring(s or ""):gsub("[^%w%-%._~]", function(c)
    return string.format("%%%02X", c:byte())
  end))
end

local function splitTab(s)
  local out = {}
  local from = 1
  while true do
    local at = s:find(SEP, from, true)
    if not at then
      out[#out + 1] = s:sub(from)
      return out
    end
    out[#out + 1] = s:sub(from, at - 1)
    from = at + 1
  end
end

local function num(v)
  local n = tonumber(v)
  if n == nil then return 0 end
  return n
end

-- MPRIS отдаёт длину в микросекундах; оставляем мс.
local function lengthMs(raw)
  local n = num(raw)
  if n <= 0 then return 0 end
  if n > 100000000 then return n / 1000 end -- µs
  if n > 100000 then return n / 1000 end
  return n
end

-- «Song - Someone Remix (feat. X)» -> «Song»: LRCLIB такие суффиксы не знает.
local function cleanTitle(title)
  local t = tostring(title or "")
  t = t:gsub("%s*%b()", "")
  t = t:gsub("%s*%[.-%]", "")
  t = t:gsub("%s+%-%s+[^%-]+$", "")
  t = t:gsub("%s+[Ff]eat%.?%s+.*$", "")
  return noctalia.string.trim(t)
end

--------------------------------------------------------------------- state

local function publishTrack()
  noctalia.state.set("track", track)
end

local function publishLyrics()
  noctalia.state.set("lines", lines)
  noctalia.state.set("plain", plain or "")
end

local function publishWords()
  noctalia.state.set("wlines", wlines)
end

local function idxIn(arr, ms)
  local lo, hi, best = 1, #arr, 0
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local t = tonumber(arr[mid].t0 or arr[mid].t) or 0
    if t <= ms then
      best = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return best
end

local function publishPos()
  if not track then return end
  local arr = (#wlines > 0) and wlines or lines
  local idx = 0
  if #arr > 0 then
    idx = idxIn(arr, lastPos)
  end
  noctalia.state.set("pos", lastPos)
  -- Метка времени сэмпла: остров компенсирует возраст до следующего тика (250 мс).
  noctalia.state.set("posAt", noctalia.nowMs())
  if idx ~= lastIdx then
    lastIdx = idx
    noctalia.state.set("idx", idx)
    local text = idx > 0 and arr[idx].text or ""
    local delta = lastPos - (tonumber(arr[idx] and arr[idx].t0) or 0)
    noctalia.log("spotify-island: " .. tostring(track.title) .. " | " .. text
      .. " | " .. string.format("%.1fs", lastPos / 1000)
      .. " d=" .. string.format("%.0fms", delta))
  end
end

--------------------------------------------------------------------- lyrics

-- Текст из самого Spotify (Spicetify-бридж): есть тайминги строк, а для
-- части треков — и тайминги слов (syllables). Предпочитаем его LRCLIB.
local function loadBridge(t)
  if not t or not t.spotifyId then return false end
  local raw = noctalia.readFile(BRIDGE_PATH)
  if not raw then return false end
  local ok, data = pcall(noctalia.json.decode, raw)
  if not ok or type(data) ~= "table" then return false end
  if tostring(data.id or "") ~= t.spotifyId then return false end
  if type(data.lines) ~= "table" or #data.lines == 0 then return false end

      -- Spotify присылает общий сдвиг текста (бывает отрицательным) — учитываем.
  local offset = tonumber(data.offset) or 0

  local out = {}
  for _, line in ipairs(data.lines) do
    local words = {}
    local distinct = {}
    if type(line.words) == "table" then
      for _, w in ipairs(line.words) do
        local text = type(w.text) == "string" and w.text or ""
        if text ~= "" then
          local t0 = (tonumber(w.t0) or tonumber(line.t0) or 0) + offset
          words[#words + 1] = { t0 = t0, text = text }
          distinct[tostring(t0)] = true
        end
      end
    end
    -- Реальная построчная синхронизация: у всех слов один и тот же t0.
    -- Подсвечивать по словам имеет смысл только когда тайминги разные.
    local wordCount = 0
    for _ in pairs(distinct) do wordCount = wordCount + 1 end
    out[#out + 1] = {
      t0 = (tonumber(line.t0) or 0) + offset,
      t1 = (tonumber(line.t1) or 0) + offset,
      text = type(line.text) == "string" and line.text or "",
      words = words,
      wordSync = wordCount > 1,
    }
  end

  wlines = out
  bridgeLoaded = true
  publishWords()
  noctalia.log("spotify-island: bridge lyrics, " .. tostring(#out) .. " lines, "
    .. "sync=" .. tostring(data.syncType))
  return true
end

local HEADERS = {
  "User-Agent: noctalia-spotify-island/0.1",
  "Accept: application/json",
}

local cachePath = function(id) return CACHE_DIR .. "/lyr-" .. id .. ".json" end

-- Возвращает true, если удалось получить синхронизированный текст.
local function applyLyrics(id, raw, remember)
  if type(raw) ~= "string" or raw == "" then return false end
  local ok, data = pcall(noctalia.json.decode, raw)
  if not ok or type(data) ~= "table" then return false end

  if type(data.syncedLyrics) == "string" and data.syncedLyrics ~= "" then
    local parsed = lrc.parse(data.syncedLyrics)
    if #parsed > 0 then
      lines = parsed
      plain = ""
      publishLyrics()
      if remember ~= false then noctalia.writeFile(cachePath(id), raw) end
      return true
    end
  end

  if type(data.plainLyrics) == "string" and data.plainLyrics ~= "" then
    lines = {}
    plain = data.plainLyrics
    publishLyrics()
    if remember ~= false then noctalia.writeFile(cachePath(id), raw) end
  end
  return false
end

local function bestMatch(arr, wantMs)
  local synced, plainBest, syncedDelta = nil, nil, 6
  for _, item in ipairs(arr or {}) do
    if item.instrumental ~= true then
      local delta = math.abs(num(item.duration) - wantMs / 1000)
      if type(item.syncedLyrics) == "string" and item.syncedLyrics ~= "" and delta <= syncedDelta then
        synced, syncedDelta = item, delta
      end
      if not plainBest and type(item.plainLyrics) == "string" and item.plainLyrics ~= "" then
        plainBest = item
      end
    end
  end
  return synced or plainBest
end

local function searchByName(t, title, token, onMiss)
  local url = "https://lrclib.net/api/search?track_name=" .. urlencode(title)
    .. "&artist_name=" .. urlencode(t.artist)
  noctalia.http({ url = url, headers = HEADERS }, function(res)
    if token ~= lyricsToken then return end
    if not (res and res.ok and res.status == 200) then return onMiss() end
    local ok, arr = pcall(noctalia.json.decode, res.body)
    if not ok or type(arr) ~= "table" then return onMiss() end
    local best = bestMatch(arr, num(t.lenMs))
    if best then
      local enc = noctalia.json.encode(best)
      if enc and applyLyrics(t.id, enc) then return end
      if enc then applyLyrics(t.id, enc) end
    end
    onMiss()
  end)
end

local function searchByQuery(t, title, token, onMiss)
  local q = "https://lrclib.net/api/search?q=" .. urlencode((t.artist or "") .. " " .. title)
  noctalia.http({ url = q, headers = HEADERS }, function(res)
    if token ~= lyricsToken then return end
    if not (res and res.ok and res.status == 200) then return onMiss() end
    local ok, arr = pcall(noctalia.json.decode, res.body)
    if not ok or type(arr) ~= "table" or #arr == 0 then return onMiss() end
    local best = bestMatch(arr, num(t.lenMs))
    if best then
      local enc = noctalia.json.encode(best)
      if enc then applyLyrics(t.id, enc) end
    end
  end)
end

local function finishNoLyrics(t)
  noctalia.log("spotify-island: no lyrics for " .. tostring(t.title))
end

local function fetchLyrics(t)
  if PROVIDER ~= "lrclib" then
    lines, plain = {}, ""
    publishLyrics()
    return
  end

  local cached = noctalia.readFile(cachePath(t.id))
  if cached and applyLyrics(t.id, cached, false) then return end

  lyricsToken = lyricsToken + 1
  local token = lyricsToken
  local duration = math.floor(num(t.lenMs) / 1000)
  local titles = { t.title }
  local cleaned = cleanTitle(t.title)
  if cleaned ~= "" and cleaned ~= t.title then table.insert(titles, cleaned) end

  local step = 1
  local function nextStep()
    if token ~= lyricsToken then return end
    local title = titles[step]
    step = step + 1
    if not title then
      finishNoLyrics(t)
      return
    end
    local url = "https://lrclib.net/api/get?artist_name=" .. urlencode(t.artist)
      .. "&track_name=" .. urlencode(title)
      .. "&album_name=" .. urlencode(t.album)
      .. "&duration=" .. tostring(duration)

    noctalia.http({ url = url, headers = HEADERS }, function(res)
      if token ~= lyricsToken then return end
      if res and res.ok and res.status == 200 and applyLyrics(t.id, res.body) then return end
      searchByName(t, title, token, function()
        searchByQuery(t, title, token, nextStep)
      end)
    end)
  end

  nextStep()
end

--------------------------------------------------------------------- artwork

-- Обложки живут на i.scdn.co, который в этой сети доступен только через
-- локальный прокси. Noctalia запускается без proxy-переменных окружения,
-- поэтому прокси задаётся настройкой, а если она пуста — берём env.
local function resolveProxy()
  local configured = noctalia.getConfig("proxy_url")
  if type(configured) == "string" and configured ~= "" then return configured end
  for _, key in ipairs({ "HTTPS_PROXY", "https_proxy", "ALL_PROXY", "all_proxy" }) do
    local value = noctalia.getenv(key)
    if value and value ~= "" then return value end
  end
  return nil
end

local PROXY = resolveProxy()

local function fetchArt(t)
  if type(t.art) ~= "string" or t.art == "" then return end
  local path = CACHE_DIR .. "/art-" .. t.id .. ".jpg"
  if noctalia.fileExists(path) then
    t.artPath = path
    publishTrack()
    return
  end

  artToken = artToken + 1
  local token = artToken

  local function adopt()
    if token ~= artToken then return end
    if track and track.id == t.id and noctalia.fileExists(path) then
      track.artPath = path
      publishTrack()
    end
  end

  -- Встроенный загрузчик шелла в этой сети отваливается по таймауту
  -- (curl=28) и не вызывает колбэк, поэтому сначала пробуем curl,
  -- а его — как резерв.
  local argv = { "curl", "-fsSL", "-m", "20" }
  if PROXY then
    table.insert(argv, "--proxy")
    table.insert(argv, PROXY)
  end
  table.insert(argv, "-o")
  table.insert(argv, path)
  table.insert(argv, t.art)

  noctalia.runAsync(argv, function(r)
    if token ~= artToken then return end
    if r and r.exitCode == 0 then
      adopt()
      return
    end
    noctalia.download(t.art, path, function(ok)
      if ok then adopt() end
    end)
  end, 30000)
end

--------------------------------------------------------------------- player

local function reanchor(posMicros)
  if posMicros then
    posAnchorMs = posMicros / 1000
    posAnchorAt = noctalia.nowMs()
    return
  end
  noctalia.runAsync({ "playerctl", "--player=" .. PLAYER, "position" }, function(r)
    if r and r.exitCode == 0 then
      local sec = tonumber(noctalia.string.trim(r.stdout or ""))
      if sec then
        posAnchorMs = sec * 1000
        posAnchorAt = noctalia.nowMs()
      end
    end
  end)
end

local function syncVisible()
  if not track then
    if islandShown then
      islandShown = false
      noctalia.layer.hide("island")
    end
    return
  end

  local playing = track.status == "Playing"
  local visible = playing or (not HIDE_PAUSED and track.status == "Paused")
  local want = visible and not userHidden

  if want and not islandShown then
    islandShown = true
    noctalia.layer.show("island")
  elseif not want and islandShown then
    islandShown = false
    noctalia.layer.hide("island")
  end
end

local function onEvent(line)
  local f = splitTab(line)
  if #f < 8 then return end

  local player, status = f[1], f[2]
  local title, artist, album = f[3], f[4], f[5]
  if title == nil or title == "" then return end

  local lenMs = lengthMs(f[6])
  local art = f[7]
  local posMicros = num(f[8])
  local trackRef = f[9] or ""
  local spotifyId = trackRef:match("track/(%w+)$") or trackRef:match("track:(%w+)$")
  local identity = spotifyId or (trackRef ~= "" and trackRef)
    or (title .. "|" .. artist .. "|" .. album .. "|" .. tostring(lenMs))
  local id = spotifyId or hash(identity)

  local isNewTrack = (not track) or track.id ~= id or track.title ~= title
  local changed = isNewTrack or track.status ~= status

  if changed then
    if isNewTrack then
      -- Invalidate old LRCLIB callbacks even if this track is satisfied by the
      -- Spotify bridge or cache and therefore starts no new HTTP request.
      lyricsToken = lyricsToken + 1
      lines, plain, wlines = {}, "", {}
      lastIdx = -1
      bridgeLoaded = false
      publishLyrics()
      publishWords()
    end

    track = {
      id = id,
      title = title,
      artist = artist,
      album = album,
      lenMs = lenMs,
      art = art,
      artPath = (track and track.id == id and track.artPath) or nil,
      status = status,
      player = player,
      spotifyId = spotifyId,
    }
    publishTrack()

    reanchor(posMicros)

    if isNewTrack then
      fetchArt(track)
      if not loadBridge(track) then
        fetchLyrics(track)
      end
    end

    syncVisible()
  end
end

--------------------------------------------------------------------- boot

if not noctalia.commandExists("playerctl") then
  noctalia.log("spotify-island: playerctl not found — install playerctl")
  noctalia.state.set("err", "playerctl missing")
  return
end

noctalia.state.watch("toggle", function()
  userHidden = not userHidden
  syncVisible()
end)

function onIpc(event)
  if event == "toggle" then
    noctalia.state.set("toggle", (noctalia.state.get("toggle") or 0) + 1)
  end
end

noctalia.runStream(CMD, onEvent)

--------------------------------------------------------------------- tick

-- Позиция из самого Spotify (Spicetify.Player.getProgress() через мост).
-- Это тот же clock, что у UI Spotify, поэтому текст идёт 1:1, без дрейфа MPRIS.
local function readPlaybackClock()
  local raw = noctalia.readFile(PLAYBACK_PATH)
  if not raw then return false end
  local ok, data = pcall(noctalia.json.decode, raw)
  if not ok or type(data) ~= "table" then return false end
  if track and track.spotifyId and tostring(data.id or "") ~= track.spotifyId then return false end

  local at = tonumber(data.at) or 0
  local now = noctalia.nowMs()
  if at <= 0 or now - at > 1500 or at > now + 500 then return false end

  local p = tonumber(data.position)
  if not p then return false end
  if data.paused == true then
    posAnchorMs = p
  else
    posAnchorMs = p + (now - at)
  end
  posAnchorAt = now
  bridgeClockAt = at
  return true
end

function update()
  if not track then return end

  local fromBridge = readPlaybackClock()

  if track.status == "Playing" then
    lastPos = posAnchorMs + (noctalia.nowMs() - posAnchorAt)
  else
    lastPos = posAnchorMs
  end
  if lastPos < 0 then lastPos = 0 end

  publishPos()

  ticks = ticks + 1
  if ticks % 4 == 0 and not bridgeLoaded and #wlines == 0 then
    -- Бридж отправляет текст через ~1-2 с после смены трека.
    loadBridge(track)
  end
  -- MPRIS — только фолбэк: если мост молчит дольше секунды, сверяемся с плеером.
  if ticks % 4 == 0 and not fromBridge
    and (bridgeClockAt == 0 or noctalia.nowMs() - bridgeClockAt > 1200) then
    reanchor(nil)
  end
end
