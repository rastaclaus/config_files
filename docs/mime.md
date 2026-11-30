# Приложения по умолчанию (XDG MIME)

«Чем открывать» на машине решают два файла:

| файл | роль |
|---|---|
| `mimeapps.list` (в репозитории) → `~/.config/mimeapps.list` | явные умолчания и правки списков |
| `/usr/share/applications/mimeinfo.cache` | какие `.desktop` вообще умеют тип |

`~/.config/mimeapps.list` имеет приоритет над системными каталогами, поэтому
весь выбор живёт в репозитории и переезжает между хостами. GIO (Nautilus,
порталы, `gio open`, `xdg-open` на niri) читает `[Default Applications]`,
затем рекомендованные приложения из `mimeinfo.cache`, затем **родительские
MIME-типы**: `text/x-python` → `text/plain`. Благодаря наследованию достаточно
задать `text/plain`, но типы, которые уже заняты другим приложением
(`application/json` и `application/yaml` — Throne, `text/xml` — Chromium),
перечислены явно.

## Что выбрано

| тип | приложение | почему |
|---|---|---|
| `x-scheme-handler/http`, `https`, `about`, `unknown`, `text/html` | `chromium-wayland.desktop` | основной браузер; раньше `about`/`unknown` уходили в Chromium |
| `inode/directory` | `yazi.desktop` | в niri **нет** встроенного файлового менеджера; yazi уже стоит из base-манифеста |
| архивы | `org.gnome.Nautilus.desktop` | yazi архивы не распаковывает; Nautilus и так стоит зависимостью `xdg-desktop-portal-gnome` |
| `text/plain` и код | `org.neovim.nvim.desktop` | обёртка из `applications/`, запускает `kitty nvim %F` |
| `application/pdf`, `epub+zip`, `mobi`, `oxps` | `org.pwmt.zathura-pdf-mupdf.desktop` | zathura + mupdf читает PDF и EPUB одним бэкендом |
| `image/vnd.djvu*` | `org.pwmt.zathura-djvu.desktop` | отдельный плагин zathura |
| `application/postscript`, `eps` | `org.pwmt.zathura-ps.desktop` | отдельный плагин zathura |
| `image/png`, `jpeg`, `gif`, `webp`, `svg+xml`, `tiff`, `heif`, `avif`, `jxl` | `imv.desktop` | Wayland-нативный просмотрщик без GNOME-зависимостей |

`text/csv`, `text/rtf` и офисные форматы намеренно не переопределены:
GIO отдаёт их LibreOffice.

## Terminal=true: обёртки Neovim и Yazi

Пакетные `org.neovim.nvim.desktop` и `yazi.desktop` объявлены с
`Terminal=true`. GLib запускает такие записи через терминал по умолчанию
(`xdg-terminal-exec` или GSettings `org.gnome.desktop.default-applications.terminal`),
которого в niri нет, поэтому запуск из rofi или файлового менеджера падал.
Обёртки в `applications/` перекрывают системные файлы (user-каталог
приоритетнее `/usr/share`) и запускают kitty сами:

```ini
Exec=kitty nvim %F      # org.neovim.nvim.desktop
Exec=kitty --title yazi yazi %f   # yazi.desktop
Terminal=false
```

`%F`/`%f` передают локальные пути; без аргументов Neovim открывает пустой
буфер, yazi — домашний каталог. Если понадобятся остальные `Terminal=true`
записи (htop, vim), достаточно поставить `xdg-terminal-exec` и задать
`TERMINAL=kitty`; для этих двух обёртки всё равно надёжнее.

После правки `.desktop` нужно обновить кэш:

```sh
update-desktop-database ~/.local/share/applications
```

## Изображения: imv вместо eog

`eog` — 9.3 MiB и тянет `gnome-desktop`/`libpeas`; `imv` — 240 KiB, работает
нативно в Wayland, листает кадры с клавиатуры и не рисует заголовок. Для
тайлового niri это удобнее. Если нужен именно eog:

```sh
sudo pacman -S eog
# затем в mimeapps.list заменить imv.desktop на eog.desktop
# (или точечно: xdg-mime default eog.desktop image/png — команда перепишет файл)
```

## Проверка

```sh
xdg-settings get default-web-browser      # chromium-wayland.desktop
xdg-mime query default inode/directory    # org.gnome.Nautilus.desktop
gio mime text/x-python                    # с наследованием типов
gio mime image/png
```

`xdg-mime query default` смотрит **точный** тип и для `text/x-python` вернёт
пусто, хотя `gio mime` покажет Neovim по наследству от `text/plain`. Это
нормально.

`xdg-mime default …` меняет именно `~/.config/mimeapps.list`, то есть файл в
репозитории: после такой команды достаточно посмотреть `git diff` и закоммитить.
