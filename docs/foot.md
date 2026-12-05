# Foot

Второй терминал (`Mod`+`Shift`+`Return` в niri/sway; kitty остаётся основным на
`Mod`+`Return`, wezterm — запасной ради персистентного SSH-mux). Конфиг почти
дефолтный: шрифт как в kitty, scrollback 10000, пейджер истории в nvim и палитры
Gruvbox. `~/.config/foot` — симлинк на `foot/`. Проверено на **foot 1.28.0**;
опции версионно-зависимы, сверяйся с `man foot.ini`. Тема — в
[theme.md](theme.md).

## Тема: переключение light/dark сигналами

В отличие от kitty/wezterm foot **не следит за xdg-desktop-portal**. Палитры
живут в двух секциях одного конфига: `[colors-dark]` и `[colors-light]`
(файлы `foot/gruvbox-{dark,light}.ini`, подключаются через `include`; порты
`kitty/{dark,light}-theme.auto.conf`, hex без `#`). Переключение:

- хук `wayland/theme-hooks.d/23-foot.sh`: `SIGUSR1` = dark, `SIGUSR2` = light
  (`pkill -USR1/-USR2 -x foot`). Это **основной** механизм авто-темы, а не
  страховка, как у kitty: без хука foot тему не сменит;
- бинды `color-theme-switch-dark/light/toggle` (по умолчанию не назначены);
- `initial-color-theme` для новых окон берётся **из state-файла**
  `~/.local/state/dotfiles/foot/theme.ini` (его пишет `theme-sync`, фрагменты —
  `theme/{dark,light}/foot.ini`, подключаются из `foot.ini` через `include`).
  Статичное значение в конфиге не годится: окно, открытое по биндингу в
  light-режиме, стартовало бы тёмным — foot читает конфиг только при запуске,
  а хук перекрашивает лишь уже существующие окна.

Открытые окна перекрашиваются без перезапуска. `foot --server` тоже принимает
сигналы и переключает всех клиентов сразу (мы запускаем обычные инстансы).

Отличия от kitty, о которых легко забыть:

- **Сигнал не перечитывает конфиг.** SIGUSR1/2 только меняют секцию палитры;
  правки `foot.ini` и самих палитр подхватываются лишь новыми окнами. У kitty
  SIGUSR1 перечитывает конфиг целиком.
- Таб-барных цветов нет: у foot нет вкладок и сплитов (для этого tmux/shpool).
- `include` принимает только абсолютный путь или `~/...` (относительные пути
  не работают, поэтому в foot.ini — `~/.config/foot/...`).

## Шрифт

Как в kitty: `Noto Sans Mono:size=11.25`, JetBrains Mono — fallback для
отсутствующих глифов (fontconfig-список через запятую). Нюанс: kitty считает
пункты с учётом DPI, а foot по умолчанию `dpi-aware=no` — размер умножается
только на scale монитора. На desktop (scale 1) картинка совпадает; на ambb
(scale 1.4) сверить визуально и при расхождении положить `dpi-aware=yes` в
host-override `hosts/ambb/config/foot/`.

## Scrollback и пейджер истории

`[scrollback] lines=10000` (дефолт foot всего 1000, у kitty 2000). История
открывается в nvim на `ctrl+shift+page_up` — та же клавиша, что в kitty:

```ini
[key-bindings]
pipe-scrollback=[sh -c "$HOME/.config/foot/pager.sh"] Control+Shift+Page_Up
```

Команда `pipe-*` спавнится без шелла и не раскрывает `~`, поэтому обёртка —
`sh -c` с подстановкой `$HOME` (а не литеральный `~/.config/foot/pager.sh`,
на котором foot пишет `failed to spawn`).

`pipe-scrollback` отдаёт весь скроллбак в stdin команды, но запускает её **без
pty и без шелла**. Поэтому обёртка `foot/pager.sh` двухшаговая:

1. вызов из foot: слить stdin во временный файл, открыть новое окно foot,
   которое перезапускает скрипт с `--view <file>`;
2. `--view`: уже внутри pty — kitty-рецепт `nvim_open_term` (nvim 0.12+):
   `nvim ... +'call nvim_open_term(0, {})' -` читает файл через stdin, ANSI
   сохраняются, поиск `/` и навигация работают, `q` = `ZQ` выходит без
   сохранения; временный файл удаляется после выхода.

Отличие от kitty: `INPUT_LINE_NUMBER` foot не передаёт — nvim открывает историю
с начала файла, а не с текущей позиции скролла.

## SSH и terminfo

foot ставит `TERM=foot` (запись есть в ncurses). На удалённом хосте без
terminfo-базы посвежее записи может не быть — как с `xterm-kitty` в
[docs/kitty.md](kitty.md), разовый пролив:

```sh
infocmp -a foot | ssh host tic -x -o ~/.terminfo /dev/stdin
```

ssh kitten у foot нет; обычного `ssh` достаточно (OSC 52 клипборд foot
поддерживает сам). Персистентные SSH-сессии — по-прежнему wezterm
(`wezterm connect SSHMUX:<host>`) или shpool.

## Проверка

- `foot --check-config` — парсер конфига (в т.ч. include-файлы);
- `foot --app-id foot-test sh -c 'sleep 300'`, затем
  `wayland/theme-hooks.d/23-foot.sh light|dark` — окно должно перекраситься;
  запись появится в `~/.local/state/dotfiles/theme-hooks.log`;
- `install/verify.sh` проверяет симлинк, парсер и биндинги композиторов.