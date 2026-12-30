# Spotify Island

Плагин Noctalia Shell v5 (Luau, `plugin_api = 43`): Dynamic Island под баром с
крупной строкой песни и виджет с текстом на рабочем столе.

## Входы

| Вход | Файл | Что делает |
| --- | --- | --- |
| `service` | `service.luau` | MPRIS через `playerctl`, текст из Spotify-бриджа или LRCLIB, обложки, `noctalia.state` |
| `island` | `island.luau` | `[[layer]]` overlay: компакт и раскрытие с кнопками |
| `tile` | `tile.luau` | плитка бара: строка/название, ЛКМ — остров, колесо — громкость |
| `desktop` | `desktop.luau` | `[[desktop_widget]]`: обложка, окно строк, прогресс |
| `anim` | `anim.luau` | `lerp`/easing и смешивание hex-цветов |

## Дизайн острова

**Компакт (50 px, 460 px):** обложка 30, текущая строка `lyric_font_size` (15)
акцентом палитры, под ней следующая строка (13) приглушённо, справа время,
внизу тонкий прогресс. Названия трека здесь нет — только текст.

**Раскрытие (212 px, 560 px) по наведению или клику (пин):** заголовок
(название + артист + время), ряд кнопок `−10s / prev / play-pause / next / +10s`
и окно из трёх строк: прошедшая, текущая (крупнее, акцент, по словам если есть),
следующая.

Позиция: `island_margin_top = 40` — бар занимает 34 px, остров висит в 6 px под ним.

## Анимации

В 5.4.1 нет анимации свойств: `translateX/translateY`, `scale`, `rotation`,
`clip` появились только в API 52 (Noctalia 5.5+). Поэтому плавность своя, на
кадрах (`onFrameTick`, ~30 fps):

* высота слоя (`noctalia.layer.configure`) интерполируется 50 → 212 за 260 мс,
  ширина контента, радиус, отступы и размер шрифта — вместе с ней;
* блок раскрытия проявляется групповым `opacity`, компакт гаснет;
* смена строки — фейд 220 мс + подмешивание акцента;
* смена трека — короткая вспышка бордера;
* прогресс пересчитывается покадрово, а не раз в 250 мс.

Проверено по логу: `50 → 65 → 110 → 144 → 168 → 187 → 201 → 209 → 212` за ~250 мс,
обратно так же.

## Цвета — живьём из палитры

Все цвета — роли Noctalia (`primary`, `on_surface`, `on_surface_variant/0.72`,
`surface_container/0.92`, `outline_variant/0.45`), хост резолвит их сам, поэтому
при смене обоев/схемы остров перекрашивается без перезапуска плагина
(проверено переключением `theme-mode-set light|dark`).

`noctalia.getColor(role)` вызывается **на каждом кадре** — только там, где нужен
hex для микса (подсветка слов, вспышка бордера). Раньше значение кэшировалось на
загрузке скрипта, из-за чего текст оставался фиолетовым после смены палитры.

## Текст из Spotify (bridge)

Spotify отдаёт `color-lyrics` с таймингами строк, а для части треков — и с
таймингами слов (`syllables`). Мост:

| Часть | Файл | Роль |
| --- | --- | --- |
| Spicetify-расширение | `~/dev/spicetify-extensions/spotify-island-bridge.js` | тянет color-lyrics текущего трека, POST-ит JSON |
| Приёмник | `bridge/receiver.py` | `systemd --user`, `127.0.0.1:8770`, пишет `cache/spotify-lyrics.json` |
| Плагин | `service.luau` | сопоставляет `mpris:trackid` с файлом, публикует `wlines` |

Сервис предпочитает бридж, LRCLIB — fallback. Пословная подсветка включается,
только если у слов разные тайминги (`SYLLABLE_SYNCED`); на `LINE_SYNCED`
подсвечивается строка целиком.

```fish
cp ~/dev/spicetify-extensions/spotify-island-bridge.js ~/.config/spicetify/Extensions/
spicetify config extensions spotify-island-bridge.js && spicetify apply
systemctl --user enable --now spotify-lyrics-bridge.service
```

## Прокси для обложек

Noctalia запускается без `HTTP(S)_PROXY`, а `i.scdn.co` в этой сети доступен
только через sing-box. Обложки качаются `curl --proxy`:

* настройка `proxy_url` (сейчас `http://127.0.0.1:11085`),
* если пусто — берутся `HTTPS_PROXY`/`ALL_PROXY` из окружения процесса.

## Настройки

`island_margin_top`, `island_width`, `island_expanded_width`, `background_opacity`,
`accent_color`, `lyric_font_size`, `show_next_line`, `show_controls`, `seek_step`,
`show_progress`, `show_island_on_start`, `hide_when_paused`,
`island_always_expanded` (диагностика), `lyrics_provider`, `poll_ms`, `proxy_url`,
`desktop_lines`, `desktop_font_size`, `art_size`, `tile_show_lyrics`.

## Включение и отладка

```fish
noctalia plugins lint ~/dev/noctalia-plugins/spotify-island
noctalia msg plugins enable vlad-dev/spotify-island
noctalia msg plugins disable vlad-dev/spotify-island && noctalia msg plugins enable vlad-dev/spotify-island
tail -n 50 ~/.cache/noctalia/noctalia.log
```
