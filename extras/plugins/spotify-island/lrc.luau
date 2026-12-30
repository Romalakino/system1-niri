--!nonstrict
-- Минимальный парсер LRC: "[mm:ss.xx] текст", несколько меток на строку,
-- строки без меток пропускаются. Возвращает отсортированный массив { t, text }.

local M = {}

local function addLine(out, ms, text)
  if text == nil then return end
  text = noctalia.string.trim(text)
  if text == "" then return end
  out[#out + 1] = { t = ms, text = text }
end

function M.parse(raw)
  local out = {}
  if type(raw) ~= "string" or raw == "" then return out end

  for line in raw:gmatch("[^\r\n]+") do
    local text = line:gsub("%[%d+:%d+%.%d+%]", ""):gsub("%[%d+:%d+%]", "")
    local any = false

    for mm, ss, frac in line:gmatch("%[(%d+):(%d+)%.(%d+)%]") do
      any = true
      local ms = tonumber(frac) or 0
      if #frac == 2 then
        ms = ms * 10
      elseif #frac == 1 then
        ms = ms * 100
      end
      addLine(out, (tonumber(mm) * 60 + tonumber(ss)) * 1000 + ms, text)
    end

    if not any then
      for mm, ss in line:gmatch("%[(%d+):(%d+)%]") do
        addLine(out, (tonumber(mm) * 60 + tonumber(ss)) * 1000, text)
      end
    end
  end

  table.sort(out, function(a, b) return a.t < b.t end)
  return out
end

-- Индекс последней строки, начавшейся не позже ms (0 — раньше первой).
function M.indexAt(lines, ms)
  local lo, hi, best = 1, #lines, 0
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    if lines[mid].t <= ms then
      best = mid
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  return best
end

return M
