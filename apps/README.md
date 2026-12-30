# Темы приложений

Модули ставятся по отдельности. Сначала сохраните копию файлов, которые будете редактировать. Все пути ниже указаны от корня репозитория.

| Приложение | Как подключить |
| --- | --- |
| Firefox | Откройте `about:support`, найдите папку профиля и закройте Firefox. Объедините [chrome](firefox/chrome) и [user.js](firefox/user.js) с одноимёнными файлами профиля. Выберите тему «Системная — авто». Прозрачная новая вкладка показывает фон композитора. CSS затрагивает панели браузера и стартовую страницу. |
| Codex | В настройках оформления импортируйте по одной строке из [light.txt](codex/light.txt) и [dark.txt](codex/dark.txt) в соответствующие варианты. Включите системный режим. |
| OpenCode | Поместите [system1-theme](opencode/system1-theme) в `~/.config/opencode/plugins/`, а [system1.json](opencode/system1.json) в `~/.config/opencode/themes/`. Перезапустите приложение, выберите System1 и системный режим. Плагин рассчитан на Desktop с контрактом 1.20. |
| Файлы GNOME | Скопируйте [system1-files.css](nautilus/system1-files.css) в `~/.config/gtk-4.0/`. В начало `gtk.css` добавьте `@import url("system1-files.css");`. Перезапустите Nautilus после завершения копирования файлов. |
| Steam | Для уже установленного Millennium поместите [SYSTEM-1](steam/SYSTEM-1) в `~/.steam/root/millennium/themes/`, выберите тему и перезапустите клиент. Тема меняет оболочку и библиотеку, сохраняет цвет обложек. Обновления клиента могут менять CSS-классы. |

## Spotify

Нужны нативный клиент и настроенный Spicetify. Сохраните прежние значения `current_theme`, `color_scheme` и `inject_theme_js`. Если папка SYSTEM-1 уже есть, сначала переместите её в резервную копию.

```bash
mkdir -p ~/.config/spicetify/Themes
cp -r apps/spotify/SYSTEM-1 ~/.config/spicetify/Themes/
spicetify config current_theme SYSTEM-1 color_scheme Dark inject_css 1 replace_colors 1 inject_theme_js 1
spicetify apply
~/.config/system1/bin/sync-mode
```

Dark — базовая палитра. Светлая задана в CSS. Если клиент принудительно включает тёмное оформление, скрипт темы считывает локальный `system1-mode.json`. Хук Noctalia обновляет его при смене режима в доступном для записи каталоге `/opt/spotify/Apps/xpui`. Для другой установки измените путь `xpui` в `bin/sync-mode`. Скрипт темы не требует Spotify Island.

## SDDM

Проверьте форму без выхода из системы. В тестовом окне используйте только фиктивные данные.

```bash
sddm-greeter-qt6 --test-mode --theme "$PWD/apps/sddm/system1"
```

Если форма отображается нормально и в системе ещё нет одноимённой темы, установите её отдельно.

```bash
sudo cp -r apps/sddm/system1 /usr/share/sddm/themes/
sudo install -Dm644 apps/sddm/theme.ini /etc/sddm.conf.d/90-system1.conf
```

Дневной режим действует с 07:00 до 19:00 по местному времени. Время меняется в функции `daylight` в Main.qml. Кнопка у часов переключает режим вручную. Для возврата прежнего экрана входа переместите созданный `90-system1.conf` за пределы `sddm.conf.d`. Изменения применятся при следующем запуске SDDM.
