# SYSTEM-1 / Niri

Пиксельный рабочий стол для **Niri + Noctalia**. Днём — мягкий серый фон `#E6E6E6` и красное солнце. Ночью — чёрное небо с месяцем. Облака двигаются, а на пустом рабочем столе через 10 секунд прячутся панель, док и курсор.

| День | Ночь |
|:---:|:---:|
| ![Дневные обои](previews/light.png) | ![Ночные обои](previews/dark.png) |
| ![Светлая палитра иконок](previews/System1-apps-light.png) | ![Тёмная палитра иконок](previews/System1-apps-dark.png) |

Адаптация [FUTC-Coding/SYSTEM-1](https://github.com/FUTC-Coding/SYSTEM-1) для Niri. В этой версии три группы панели разделены прозрачными промежутками, у окон квадратные углы, а переключение режима синхронизирует обои, иконки и Spotify. Цвета меняются в темах приложений. Яркость дисплея остаётся прежней.

[Темы приложений](apps/README.md) · [Скачать ZIP](https://github.com/Romalakino/system1-niri/archive/refs/heads/main.zip) · [Заставка](previews/saver.png)

## Установка

Сборка проверена на CachyOS с Niri 26.04 (модифицированная сборка) и Noctalia 5.8.0. Нужен **Noctalia v5** с командой `noctalia msg`, шрифтом Tabler в `/usr/share/noctalia/assets/fonts/` и поддержкой конфигурации TOML. На других версиях сначала проверьте KDL, особенно правила размытия.

Для Arch и CachyOS установите Niri и Noctalia, затем зависимости сборки.

```bash
sudo pacman -S --needed base-devel git wayland wayland-protocols libglvnd mesa python python-pillow python-fonttools breeze-icons fontconfig glib2
git clone https://github.com/Romalakino/system1-niri.git
cd system1-niri
./build.sh
./check.sh
```

Сборка компилирует фон и помощник idle, создаёт иконки из установленного Breeze и пиксельный шрифт из Tabler. Проверка устанавливает файлы во временный каталог, валидирует настройки, отрисовывает оба режима и проверяет автоскрытие. Для отрисовки нужен рабочий EGL. Дополнительно можно пересоздать картинки через `./render.sh` с ImageMagick и librsvg.

### Подключение

1. Сохраните текущие конфиги Niri, Noctalia и файл `~/.local/state/noctalia/settings.toml`, если он есть. Запомните текущую тему иконок. Запустите установку от своего пользователя.

   ```bash
   ./install.sh
   fc-cache -f
   systemctl --user daemon-reload
   ```

   Установщик копирует файлы, не заменяет существующие цели и не запускает службы. Для ручного переноса укажите пустой каталог, например `./install.sh "$PWD/build/stage"`.

2. Для нового профиля Niri подключите готовый [конфиг](niri/config.kdl).

   ```bash
   mkdir -p ~/.config/niri
   cp -n niri/entry.kdl ~/.config/niri/config.kdl
   niri validate
   ```

   Если у вас уже есть `config.kdl`, сохраните свои клавиши, ввод и мониторы. Добавьте строки ниже. Замените существующий запуск Noctalia, чтобы оболочка не стартовала дважды.

   ```kdl
   include "~/.config/system1/niri.kdl"
   include "~/.config/system1/niri/cfg/firefox-glass.kdl"
   include "~/.config/system1/niri/cfg/firefox-pip.kdl"
   spawn-sh-at-startup "exec ~/.config/system1/bin/shell"
   ```

3. В работающем сеансе Niri с Noctalia выполните команды ниже. Для загрузки пиксельного шрифта панели войдите в новый сеанс после сохранения работы.

   ```bash
   noctalia msg config-reload
   noctalia msg color-scheme-set custom System1
   noctalia msg theme-mode-set auto
   ~/.config/system1/bin/sync-mode
   systemctl --user enable --now system1-bg.service niri-idle-bar.service
   ```

   Если панель осталась прежней, проверьте секцию `[bar.default]` в `~/.local/state/noctalia/settings.toml`. Настройки из интерфейса имеют приоритет над [overlay.toml](system1/overlay.toml). Для проверки переключайте `noctalia msg theme-mode-set light`, `dark` и `auto`. Для положения солнца можно создать локальный файл `~/.config/system1/location` с широтой и долготой через пробел. После изменения перезапустите `system1-bg.service`.

## Что входит

| Компонент | Назначение |
|---|---|
| [Niri](niri) | Анимации, рамки, тени и клавиши. Mod+Space открывает меню, Mod+S — центр управления, Mod+Q закрывает окно. Для Mod+Return нужен Alacritty. |
| [Noctalia](system1/overlay.toml) | Панель без обводки, док, палитры и заставка после трёх минут простоя. Заставка не блокирует сеанс. Сохраните свои настройки блокировки. |
| [Иконки](icons) | По 156 SVG для приложений в каждой теме. Иконки папок, файлов, устройств и действий собираются в девяти размерах. |
| [Firefox PiP](extras/pip) | Плавающее окно 448 × 252. Дополнительная служба следует за рабочими пространствами, использует локальный PipeWire для полноэкранного режима. Возможны рывки. |
| [Приложения](apps/README.md) | Firefox, Spotify / Spicetify, Steam / Millennium, Nautilus, OpenCode, Codex и SDDM. Устанавливаются отдельно. |
| [Spotify Island](extras/plugins/spotify-island) | Дополнительная панель с текстом песни. Плагин поддерживает LRCLIB и локальный мост Spicetify. |
| [LED Strip](extras/plugins/led-strip) | Опциональный контроллер BLE. Укажите адрес своего устройства и выход в локальном `~/.config/system1/led.env`. Для режима Ambilight используется захват экрана. |

Для PiP нужны Python GI, Pycairo, GTK 3, gtk-layer-shell, GStreamer, PipeWire и поддержка трансляции окон в Niri. Подключение — `systemctl --user enable --now niri-pip.service`. Для дополнительных виджетов см. [плагины Noctalia](https://github.com/Romalakino/noctalia-plugins). В основной панели используются встроенные виджеты. Личные автозапуски, настройки сети, профили и списки скрытых программ исключены.

![Часы и пиксельный журавль](previews/saver.png)

## Возврат прежнего вида

Остановите включённые службы, пока конфиг Niri ещё на месте.

```bash
systemctl --user disable --now niri-idle-bar.service system1-bg.service
systemctl --user stop system1-saver.service
# Только если включали PiP
systemctl --user disable --now niri-pip.service
```

Верните прежний конфиг Niri и автозапуск оболочки. Уберите созданную ссылку `~/.config/noctalia/system1.toml`, восстановите сохранённые настройки Noctalia и прежнюю тему иконок в GTK и KDE. Выполните `noctalia msg config-reload` и `niri validate`. Темы приложений можно откатывать независимо.

## Благодарности и лицензии

Исходный [SYSTEM-1](https://github.com/FUTC-Coding/SYSTEM-1/tree/3e7ca3f5ba4775b68d633c35e067863076527ae5) — Felix, [MIT](LICENSE). Вместо исключённого из лицензии логотипа futc.de в сборке используется [новый журавль](src/crane.svg). Departure Mono и DotGothic16 распространяются по SIL OFL, тексты лицензий лежат в [fonts](fonts). Там же находится лицензия Tabler. Лицензии протоколов Wayland приведены в заголовках XML.
