--!nonstrict
-- Помощники для анимаций. В 5.4.1 нет анимации свойств (translate/scale — API 52),
-- поэтому плавность делается покадрово: интерполяция числовых пропсов
-- (height/minWidth/radius/fontSize/opacity/margins) и смешивание цветов в hex.

local M = {}

function M.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function M.lerp(a, b, t)
  return a + (b - a) * M.clamp(t, 0, 1)
end

local function parse(hex)
  if type(hex) ~= "string" then return nil end
  local h = hex:gsub("#", "")
  if #h == 3 then
    h = h:sub(1, 1) .. h:sub(1, 1) .. h:sub(2, 2) .. h:sub(2, 2) .. h:sub(3, 3) .. h:sub(3, 3)
  end
  if #h ~= 6 and #h ~= 8 then return nil end
  local r = tonumber(h:sub(1, 2), 16)
  local g = tonumber(h:sub(3, 4), 16)
  local b = tonumber(h:sub(5, 6), 16)
  if not (r and g and b) then return nil end
  return { r = r, g = g, b = b }
end

function M.blend(from, to, t)
  local a, b = parse(from), parse(to)
  if not a or not b then return to end
  t = M.clamp(t, 0, 1)
  local function mix(x, y) return math.floor(x + (y - x) * t + 0.5) end
  return string.format("#%02X%02X%02X", mix(a.r, b.r), mix(a.g, b.g), mix(a.b, b.b))
end

function M.easeOut(t)
  t = M.clamp(t, 0, 1)
  return 1 - (1 - t) * (1 - t)
end

-- Мягкое «долетание» без перелёта: используется для высоты и ширины.
function M.easeOutCubic(t)
  t = M.clamp(t, 0, 1)
  local u = 1 - t
  return 1 - u * u * u
end

-- Лёгкий перелёт (для «попа» текста и кнопок, не для размеров слоя).
function M.easeOutBack(t, overshoot)
  t = M.clamp(t, 0, 1)
  local s = overshoot or 1.4
  local u = t - 1
  return 1 + (s + 1) * u * u * u + s * u * u
end

function M.easeInOut(t)
  t = M.clamp(t, 0, 1)
  if t < 0.5 then return 2 * t * t end
  return 1 - 2 * (1 - t) * (1 - t)
end

function M.smoothstep(t)
  t = M.clamp(t, 0, 1)
  return t * t * (3 - 2 * t)
end

-- Пульс 0..1 с периодом periodMs.
function M.pulse(nowMs, periodMs)
  return 0.5 + 0.5 * math.sin((nowMs / (periodMs or 2400)) * math.pi * 2)
end

return M
