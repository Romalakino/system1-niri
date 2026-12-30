# LED Strip (vlad)
Для этой сборки задайте SYSTEM1_LED_ADDRESS и SYSTEM1_LED_OUTPUT в окружении службы до запуска. Адрес из одних нулей в примерах замените своим.


Плагин Noctalia для BLE-ленты `ELK-BLEDOB` (`00:00:00:00:00:00`).

## Файлы

Плагин: `~/dev/noctalia-plugins/led-strip/`

| Файл | Что делает |
| --- | --- |
| `ledctl` | Python-демон + CLI: BLE, режимы, захват экрана/звука, калибровка |
| `panel.luau` | Панель управления в Noctalia |
| `widget.luau` | Виджет в баре |
| `shortcut.luau` | Шорткат для control center |
| `plugin.toml` | Описание плагина для Noctalia |

Состояние и настройки:

- `~/.local/state/led-strip/config.json` — включено, режим, яркость, цвет
- `~/.local/state/led-strip/status.json` — последний статус демона
- `~/.config/systemd/user/led-strip.service` — user-сервис демона

## Запуск

```bash
systemctl --user status led-strip.service
systemctl --user restart led-strip.service   # после правки ledctl
journalctl --user -u led-strip.service -f    # логи
```

## Команды

```bash
./ledctl status
./ledctl power on|off|toggle
./ledctl mode solid|ambient|load|rainbow|music
./ledctl brightness 1..100
./ledctl color '#RRGGBB'
./ledctl self-test
```

`color` включает режим `solid`. Режим `ambient` — это «Экран».

## Режимы

- `solid` — постоянный цвет из `config.json`
- `ambient` — цвет экрана; цвет и эффекты по фокусу окна (Niri):
  - OpenCode — постоянный красный `#FF0000`
  - Codex / ChatGPT — холодный белый `#E0EFFF`, плавное дыхание 45–100% за 7 с
  - Пустой рабочий стол — красный, плавное дыхание 12–30% за 9 с
  - Sober / Roblox / Vinegar / Quadra / Pigment — `#0000FF`
  - Браузеры (Firefox, Chrome, Brave, Zen, LibreWolf...) — динамический цвет всего экрана, в том числе при просмотре видео
  - остальные приложения — доминирующий насыщенный цвет экрана, при сером/чёрном экране тёплый янтарный fallback
- `load` — цвет по загрузке CPU (зелёный → красный)
- `rainbow` — плавный перелив
- `music` — цвет обложки Spotify + всплеск яркости на бас

## Как устроен ambient

- `gpu-screen-recorder` пишет экран `DP-2` (320×180, 8 fps), `ffmpeg` уменьшает до 32×18.
- `ambient_color()` строит гистограмму оттенков (36 корзин), выбирает самый весомый насыщенный hue, поднимает насыщенность до 65–95% и яркость до 90–100%.
- `FocusedAppColor` раз в 0.4 с спрашивает `niri msg -j focused-window` и выбирает эффект. Если фокуса нет, проверяет, пуст ли рабочий стол. Дыхание рассчитывается по косинусу относительно выбранной яркости. При дыхании и постоянном цвете захват экрана останавливается.
- Плавность перехода — сглаживание RGB с коэффициентом 0.25.

## Калибровка и «не чистый белый»

В `ledctl`:

```python
WHITE_BALANCE = (1.0, 85 / 255, 55 / 255)
```

`calibrated(color)` умножает цвет на `WHITE_BALANCE` и нормирует максимум канала. Это компенсация дохлого/слабого красного канала: белый `#FFFFFF` уходит в ленту как `(255, 85, 55)` и выглядит белым.

Если белый **розовый/красный** — зелёного и синего мало: увеличь второе/третье число, например:

```python
WHITE_BALANCE = (1.0, 105 / 255, 70 / 255)
```

Если белый **зелёный/циановый** — наоборот, уменьши.

Если меняешь `WHITE_BALANCE`, обнови ожидание в `self-test`:

```python
assert calibrated((255, 255, 255)) == (255, 85, 55)
```

После правок:

```bash
./ledctl self-test
systemctl --user restart led-strip.service
```

## Частые проблемы

- **Лента подключена, но не светится.** Проверь `./ledctl status`, `bluetoothctl info 00:00:00:00:00:00`. Если команды доходят (контроллер отвечает эхом), а света нет — железо: питание/коннектор/зависший контроллер. Сброс: передёрнуть питание 4 раза с паузой 1–3 с.
- **Не тот цвет в режиме «Экран».** Смотри `niri msg -j focused-window`: `app_id`/`title` должны попадать под правила в `focused_app_color()`. Цвета приложений — константы `OPENCODE_RED`, `CODEX_WHITE`, `APP_BLUE`, `DESKTOP_RED`.
- **Тёмный/серый цвет в ambient на других приложениях.** Так задумано для почти чёрного экрана; fallback в `ambient_color()` — `hue, saturation = 0.07, 0.78`.
- **Нет звука/обложки в music.** Нужны `playerctl --player=spotify`, `parec` и кеш `~/.local/state/noctalia/plugins/data/vlad-dev/spotify-island/cache`.
- **Другой монитор для захвата.** Поменяй `OUTPUT = "DP-2"` в `ledctl`.
- **Другая лента.** Поменяй `ADDRESS` в `ledctl`.

После правки `.luau`-файлов панель/виджет подхватываются файловым watcher Noctalia; при сомнениях перезапусти Noctalia.
