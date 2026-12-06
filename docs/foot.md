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

`[scrollback] lines=10000` (дефолт foot всего 1000, у kitty 2000). Прокрутка:
`Shift+Page_Up`/`Shift+Page_Down` — страницами (дефолт foot), `Ctrl+Shift+k` /
`Ctrl+Shift+j` — по строке, как `k`/`j` в vim:

```ini
[key-bindings]
scrollback-up-line=Control+Shift+k
scrollback-down-line=Control+Shift+j
```

История открывается в nvim на `Ctrl+Shift+h` **в текущем окне** (`Page_Up` из
kitty оставлен вторым биндингом):

```ini
pipe-scrollback=[sh -c "exec $HOME/.config/foot/pager.sh"] Control+Shift+h Control+Shift+Page_Up
```

Команда `pipe-*` спавнится без шелла и не раскрывает `~`, поэтому обёртка —
`sh -c` с подстановкой `$HOME` (а не литеральный `~/.config/foot/pager.sh`,
на котором foot пишет `failed to spawn`).

`pipe-scrollback` отдаёт весь скроллбак в stdin команды, но запускает её **без
pty и без шелла**, так что nvim не может занять окно напрямую. `foot/pager.sh`
делает так:

1. находит fish, которая работает в этом окне foot (прямой потомок foot с
   pty), и проверяет, что она foreground-группа;
2. кладёт историю в `$XDG_RUNTIME_DIR/foot-pager/<fish_pid>.txt` и посылает
   fish `SIGURG`. Обработчик `__foot_scrollback_pager` из
   `fish/conf.d/foot-pager.fish` запускает этот же скрипт с `--view` уже в pty
   текущего окна. `SIGURG` выбран потому, что по умолчанию игнорируется:
   старые fish без обработчика не завершатся;
3. `--view` — kitty-рецепт `nvim_open_term` (nvim 0.12+):
   `nvim ... +'call nvim_open_term(0, {})' -` читает файл через stdin, ANSI
   сохраняются, поиск `/` и навигация работают, `q` = `ZQ` выходит без
   сохранения; временный файл удаляется после выхода. Набранная, но не
   отправленная строка в fish после выхода из nvim остаётся на месте, а форма
   курсора возвращается к текущему vi-режиму (beam в insert): nvim оставляет
   block, и fish не получает `fish_postexec` для команды из обработчика.

Когда текущее окно занять нельзя — работает zellij/tmux/nvim/ssh (fish не
foreground), шелл не fish, это `foot --server` с несколькими окнами или окно
без pty, — скрипт откатывается к прежнему поведению: открывает отдельное окно
foot и показывает историю там. Внутри zellij/tmux скроллбэк терминала всё
равно почти пуст: историю держит мультиплексор, у него свои пейджеры
(`prefix e` в tmux, `s`/`e` в zellij). Если пейджер уже открыт в этом окне,
повторное нажатие игнорируется, а не копит отложенный `SIGURG`.

**В ssh-сессии новое окно — ожидаемое поведение, а не сбой.** В окне foot
запущен `ssh`, поэтому foreground-группа принадлежит ssh-клиенту, а удалённая
fish живёт на другой машине и локальному `pager.sh` не видна: передать ей
`SIGURG` и занять текущий pty нельзя. Локальный scrollback (в нём есть и вывод
удалённой сессии) показывает новое окно. Чтобы пейджер работал в текущем окне,
запускай ssh внутри локального zellij/tmux и пользуйся их scrollback-режимом
(`s`/`e` в zellij, `prefix e` в tmux); ещё вариант — отдельный терминал
с SSH-mux (wezterm).

Отличие от kitty: `INPUT_LINE_NUMBER` foot не передаёт — nvim открывает историю
с начала файла, а не с текущей позиции скролла.

Правки `foot.ini` и `fish/conf.d/foot-pager.fish` подхватываются только новыми
окнами/сессиями: foot не перечитывает конфиг, а fish — свой при старте. Уже
открытое окно не убьётся от нового `SIGURG` (действие по умолчанию — ignore),
но пейджер в нём останется старым.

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
- `fish --no-config -i -c 'source fish/conf.d/foot-pager.fish; functions -q __foot_scrollback_pager'`
  — обработчик `SIGURG` регистрируется (и `fish -n fish/conf.d/foot-pager.fish`
  — синтаксис);
- `foot --app-id foot-test sh -c 'sleep 300'`, затем
  `wayland/theme-hooks.d/23-foot.sh light|dark` — окно должно перекраситься;
  запись появится в `~/.local/state/dotfiles/theme-hooks.log`;
- в **новом** окне foot: `Ctrl+Shift+J/K` листают историю по строке,
  `Ctrl+Shift+H` открывает nvim поверх окна, `q` возвращает fish с прежней
  набранной строкой. В окне, открытом до правки конфига, работает только
  старый биндинг: foot не перечитывает `foot.ini`;
- `install/verify.sh` проверяет симлинк, парсер и биндинги композиторов.
