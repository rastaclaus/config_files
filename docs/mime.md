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
| `x-scheme-handler/http`, `https`, `about`, `unknown`, `text/html` | `firefox.desktop` | основной браузер; раньше `about`/`unknown` уходили в Chromium |
| `inode/directory`, архивы | `org.gnome.Nautilus.desktop` | в niri **нет** встроенного файлового менеджера; Nautilus и так стоит зависимостью `xdg-desktop-portal-gnome`, умеет архивы |
| `text/plain` и код | `org.neovim.nvim.desktop` | обёртка из `applications/`, запускает `kitty nvim %F` |
| `application/pdf`, `epub+zip`, `mobi`, `oxps` | `org.pwmt.zathura-pdf-mupdf.desktop` | zathura + mupdf читает PDF и EPUB одним бэкендом |
| `image/vnd.djvu*` | `org.pwmt.zathura-djvu.desktop` | отдельный плагин zathura |
| `application/postscript`, `eps` | `org.pwmt.zathura-ps.desktop` | отдельный плагин zathura |
| `image/png`, `jpeg`, `gif`, `webp`, `svg+xml`, `tiff`, `heif`, `avif`, `jxl` | `imv.desktop` | Wayland-нативный просмотрщик без GNOME-зависимостей |

`text/csv`, `text/rtf` и офисные форматы намеренно не переопределены:
GIO отдаёт их LibreOffice.

## Neovim: почему своя обёртка

Пакетный `org.neovim.nvim.desktop` объявлен с `Terminal=true`. GLib запускает
такие записи через терминал по умолчанию (`xdg-terminal-exec` или настройку
GNOME), которого в niri нет, — двойной клик по файлу в Nautilus или запуск из
rofi заканчивались ошибкой. Поэтому `applications/org.neovim.nvim.desktop`
перекрывает системный файл (user-каталог приоритетнее `/usr/share`) и содержит

```ini
Exec=kitty nvim %F
Terminal=false
```

`%F` передаёт локальные пути; без аргументов открывается пустой буфер.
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
xdg-settings get default-web-browser      # firefox.desktop
xdg-mime query default inode/directory    # org.gnome.Nautilus.desktop
gio mime text/x-python                    # с наследованием типов
gio mime image/png
```

`xdg-mime query default` смотрит **точный** тип и для `text/x-python` вернёт
пусто, хотя `gio mime` покажет Neovim по наследству от `text/plain`. Это
нормально.

`xdg-mime default …` меняет именно `~/.config/mimeapps.list`, то есть файл в
репозитории: после такой команды достаточно посмотреть `git diff` и закоммитить.
