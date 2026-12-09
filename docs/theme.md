# Тема и runtime state

Репозиторий — **read-only источник конфигов**: приложения в него не пишут.
Merge-каталоги (`fish`, `helix`) дают приложению реальную папку для
записи рядом с трекнутыми файлами, а всё изменяемое в рантайме живёт в одном
каталоге:

```
~/.local/state/dotfiles/
  background-mode                      # "dark" или "light"
  rofi.rasi                            # @theme для rofi
  helix/runtime/themes/dotfiles.toml   # тема "dotfiles" (наследует gruvbox_*)
  foot/theme.ini                       # initial-color-theme для новых окон foot
  ironbar/colors.css                   # @define-color палитра
  ironbar/style.css                    # обёртка: colors.css + стили из репо
  theme-hooks.log                      # вывод хуков и коды возврата
```

Путь **захардкожен** (не `$XDG_STATE_HOME`): rofi не раскрывает переменные
окружения в `?import`.

## Как переключается

darkman вызывает хук `~/.local/share/darkman/theme` с `dark|light`; хук
показывает уведомление и запускает `wayland/theme-sync <mode>`. `theme-sync`
только пишет state-файлы и раздаёт хуки — про приложения он не знает. Каждый
файл `wayland/theme-hooks.d/` вызывается как `<NN>-<app>.sh <dark|light>` с
`THEME_STATE`, `THEME_HOOK_LOG`, `THEME_PREV_MODE`, `THEME_GUI` в окружении, под
`timeout 15`. Хук сам решает, применим ли он (нет приложения или процесса —
`exit 0`, это не ошибка), никогда не пишет в репозиторий, а его падение только
логируется в `theme-hooks.log` и переключение не ломает. Новая программа — новый
файл в каталоге, `theme-sync` не трогается.

| хук | что делает |
|---|---|
| `10-gtk.sh` | `gsettings`: `adw-gtk3(-dark)` + `color-scheme` — сигнал для всех libadwaita-приложений |
| `22-kitty.sh` | `SIGUSR1` запущенному kitty (перечитывает конфиг и заново применяет авто-тему) |
| `23-foot.sh` | `SIGUSR1`/`SIGUSR2` запущенному foot — переключение `[colors-dark]`/`[colors-light]` (сам foot за порталом не следит, хук — основной механизм) |
| `30-helix.sh` | `SIGUSR1` — helix перечитывает конфиг и тему |
| `40-tmux.sh` | `tmux set -s theme` запущенному серверу + обновление статус-строки |
| `50-fish.sh` | `SIGWINCH` fish, чтобы нарисованный промпт перекрасился сразу |
| `60-redraw.sh` | `SIGWINCH` ANSI-TUI (`htop`, `less`, `ncdu`; список расширяется `DOTFILES_THEME_REDRAW`) |

Общие помощники — `wayland/theme-hook-lib.sh` (`theme_have`, `theme_running`,
`theme_gui`, `theme_log`, `theme_state_dir`). У Neovim хука нет намеренно: он
сам следит за state-файлом.

После хуков `theme-sync` в фоне перезапускает `wayland/wallpapers.sh`, так что
обои меняются вместе с темой (`THEME_SYNC_NO_WALLPAPER=1` отключает).

## Ручное переключение

`theme-switch [dark|light]` (`applications/theme-switch` → `~/.local/bin`) — без
аргумента инвертирует `background-mode`. Если darkman запущен, он источник
истины: скрипт делает `darkman set <mode>`, тот обновляет значение портала
(`org.freedesktop.appearance`, по нему тему выбирают kitty и другие) и через
свой хук запускает `theme-sync` (иначе gsettings/portal расходились — новые
окна kitty открывались со старой темой). На headless darkman нет: скрипт сам
падает до `theme-sync`, который пишет state-файлы, а GUI-перезагрузки
пропускает. Терминал на стороне SSH-клиента он не перекрасит — палитра
клиента вне контроля сервера, меняются только цвета, которые печатают
приложения (fish, helix, tmux). rofi подхватит тему при следующем запуске,
fish — на следующем промпте, ironbar — по hot-reload обёртки; перезапускать
ничего не нужно.

## Matty

Matty: нативный клиент Mattermost (Rust/GPUI), отдельного хука нет.
`theme = "system"` в `~/.config/Matty/settings.json` заставляет его следовать
`org.freedesktop.appearance` через портал, поэтому окно перекрашивается само.
Сессия хранится в Secret Service (`gnome-keyring`), см.
[README](../README.md#gnome-keyring).

`THEME_SYNC_NO_RELOAD=1` — пропустить все перезагрузки и хуки (так `verify.sh`
остаётся без побочных эффектов).

## Обои

`wayland/wallpapers.sh` читает режим из `background-mode` и берёт только файлы
`*_dark.*` / `*_light.*` (если под режим ничего нет, берутся все обои и в stderr
уходит одна строка). Рисует через `awww` (демон поднимается сам), fallback —
`swaybg`. Панорама, чей aspect совпадает с общим боксом мониторов (±1%), режется
по выходам, половинки кэшируются в `~/Wallpapers/.slices/<layout>/` и
переиспользуются, пока раскладка не изменилась (`rm -rf ~/Wallpapers/.slices` —
сбросить). Каждая смена показывает уведомление с именем исходного файла.

Переменные: `WALLPAPER_MODE`, `WALLPAPER_IMAGE`, `WALLPAPER_NO_SLICES=1`,
`WALLPAPER_NO_NOTIFY=1`, `WALLPAPER_DIR`, `WALLPAPER_BG`.

## Merge-каталоги

`~/.config/fish` и `~/.config/helix` — настоящие каталоги, файлы в них симлинки
в репозиторий (тег `merge` в `symlinks.conf`). Файлы из `install/volatile.conf`
(`fish_variables`, `fish_frozen_*.fish`) **копируются**: локальная копия не
перезаписывается, а старый симлинк в репозиторий заменяется копией при первой
установке. Нужен новый рантайм-файл — добавь его туда, поддерживаются `*`.

## Что делает каждое приложение

- **Helix.** `~/.config/helix/runtime` — симлинк на state-каталог,
  `theme = "dotfiles"` в конфиге. Helix ищет темы в
  `$XDG_CONFIG_HOME/helix/runtime/themes` без `HELIX_RUNTIME`, поэтому тема
  работает при любом способе запуска.
- **Ironbar.** Всегда запускается с `-t <state>/ironbar/style.css`: палитра в
  `colors.css`, в репозитории только раскладка без `@define-color`. Вотчер следит
  за обёрткой, поэтому после правки репозиторного CSS нужен `theme-sync`.
- **Kitty.** Только тема, через файлы авто-темы
  `kitty/{dark,light}-theme.auto.conf`: kitty (0.38+) сам читает
  `org.freedesktop.appearance` через xdg-desktop-portal (значение отдаёт
  darkman) и перекрашивает окна на смену схемы; `22-kitty.sh` (SIGUSR1) нужен
  для правленых палитр и как страховка. Конфиг почти дефолтный:
  `Noto Sans Mono` 11.25 (JetBrains Mono подключается fontconfig как fallback);
  клавиши — [kitty.md](kitty.md).
- **Neovim.** `nvim/lua/theme.lua` следит за `~/.local/state/dotfiles` через
  `vim.uv.new_fs_event` (дебаунс 80 мс, fallback на `new_fs_poll`), поэтому уже
  открытые редакторы переключаются без внешних бинарей и RPC-сокета.
  Меняется `vim.o.background`, а тема `gruvbox` (плагин `gruvbox.nvim`,
  contrast medium — та же палитра, что у остальных приложений) подхватывает
  светлую или тёмную палитру. Встроенный `retrobox` остаётся fallback'ом: без
  плагинов (первый запуск, `NVIM_NO_PLUGINS`, офлайн) Neovim работает на нём.
  Комментарии в gruvbox перекрашены в нейтральный серый (`#a3a3a3` на тёмном
  фоне, `#6e6e6e` на светлом) вместо тёплого `#928374`; курсив сохранён.
  Докстринги Python — аквамарин gruvbox (`#8ec07c` / `#427b58`): capture
  `@string.documentation` из локального `queries/python` для Tree-sitter и
  группы `@lsp.typemod.string.documentation[.python]` для semantic tokens
  (ty), которые иначе перекрывают Tree-sitter цветом обычных строк.
- **Fish.** `fish_variables` локален и не в git. Fisher-плагинов нет: `ctrl-r` —
  нативный history pager, поведение одинаково на десктопе и headless. Из fzf.fish
  остались два поиска без нативного аналога:
  `fish/functions/fzf-git-status.fish` (`ctrl-alt-s`) и `fzf-git-log.fish`
  (`ctrl-alt-l`). `fish/conf.d/theme.fish` красит промпт из `background-mode`
  (`fish/themes/{dark,light}.theme`), так что универсальная переменная
  `background_mode` больше не нужна, а цвета не зависят от ANSI-палитры
  терминала. Там же `fish_handle_reflow 1`: без него fish 4.x игнорирует
  `SIGWINCH` в терминалах с reflow, и нарисованный промпт держит старую тему до
  `Enter` — цена в перерисовке промпта на каждый ресайз.
- **Tmux.** `.tmux.conf` держит обе палитры inline (`dark-theme-*` /
  `light-theme-*`, значения из тех же gruvbox-палитр, что у kitty и fish),
  стили используют имена
  `theme*`. Нужен tmux >= 3.8 (`theme`, `theme*`, хуки
  `client-light-theme`/`client-dark-theme`), старее — `%if` откатывает на
  статичный Solarized. State-файла нет: `theme` — серверная опция, `40-tmux.sh`
  лишь делает `tmux set -s theme <mode>`, если сервер уже запущен. Сама tmux
  смену не замечает (kitty отвечает на `OSC 11`, но не реализует
  `DECSET 2031`), поэтому сказать ей нужно явно. Режим общий для всех
  клиентов.
- **Zellij.** Отдельного хука нет: тема `dotfiles` в `zellij/config.kdl`
  задана только индексами ANSI-палитры 0–15, поэтому zellij печатает
  `38;5;N`/`48;5;N`, а терминал сам подставляет текущую dark/light-палитру.
  Достаточно перерисовки терминала (kitty — автоматически, foot — по сигналу
  `23-foot.sh`). `theme "dotfiles"` фиксирует тему, чтобы встроенный
  auto-switch zellij не подменил её на `default`/`default-light`.
- **Waybar.** В переключении не участвует, живёт в rollback-режиме со статичной
  палитрой. Вернуть в тему — сгенерировать обёртку в state-каталоге, запускать
  `waybar -s <state>/waybar/style.css` и `@import` палитру.

## Проверки и ограничения

`./install/verify.sh` сверяет state-файлы с текущим режимом, раскладку
merge-каталогов и симлинков, отсутствие битых ссылок и легаси-хуков, проверяет,
что переключение темы не меняет `git status` (он read-only и возвращает текущий
режим), что `~/.local/bin/theme-switch` указывает в репозиторий, что легаси
`background_mode` не выставлена, что хуки исполняемые и синтаксически
валидны и что хуки последнего переключения вышли с кодом 0.

`XDG_STATE_HOME` должен оставаться дефолтным. Кто как подхватывает: fish —
`SIGWINCH`, helix — `SIGUSR1` (новые окна видят сразу), neovim — свой вотчер,
rofi — при следующем запуске, tmux — на `theme-sync`
(запущенный сервер обновляется на месте, новый подхватит режим при attach).
