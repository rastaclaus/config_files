# Zellij

Мультиплексор с полностью убранным постоянным интерфейсом. `~/.config/zellij`
— симлинк на `zellij/`; ставится на все хосты, включая headless. Проверено на
**zellij 0.46.1**; опции версионно-зависимы, сверяйся с
`zellij setup --dump-config`.

## Что выключено

| опция | значение |
|---|---|
| `pane_frames` | `false` — нет рамок и заголовков панелей |
| `bars_hidden_on_start` | `"all"` — tab-bar и status-bar скрыты |
| `hidden_bars_notification` | `false` — без уведомления о скрытии |
| `mode_hints_when_bars_hidden` | `true` — клавиши режима всплывают по нажатию |
| `simplified_ui` | `true` — без powerline-стрелок, hints читаемы любым шрифтом |
| `show_startup_tips`, `show_release_notes`, `show_setup_screen` | `false` |
| `visual_bell`, `mouse_hover_*`, `session_indicator`, `swap_layout_notification` | `false` |

Постоянного statusline нет: внутри панели остаётся обычный fish prompt.
Бары можно показать на время: `Ctrl-g`, `p`, `Shift z` (ToggleBars). Обратно —
тем же сочетанием или правым кликом «Hide all bars».

## Индикатор в fish prompt

Zellij экспортирует в shell каждой панели `ZELLIJ_SESSION_NAME` и
`ZELLIJ_PANE_ID` (числовой id панели), поэтому
`fish/functions/fish_prompt.fish` показывает `[zj:<имя>:<панель>]` тем же
приглушённым цветом, что и индикатор zmx. Отдельного хука или вызова `zellij`
на каждый prompt нет. Если активны и zmx, и zellij, видны оба индикатора:
`[zmx:<имя>] [zj:<имя>:<панель>]`.

Переименование сессии в работающем shell не обновляет env, поэтому бейдж
покажет старое имя до запуска нового shell в этой панели. Живой запрос
`zellij list-sessions` на каждый prompt не делаем.

## Клавиши: unlock-first и hints вместо which-key

Пресет — `unlock-first` с дефолтным unlock `Ctrl-g`. В locked-режиме zellij не
перехватывает обычную печать и клавиши fish; `Ctrl-g` разблокирует zellij, после
чего одиночные клавиши открывают режимы:

```
Ctrl-g          unlock / обратно в locked
p               Pane     h/j/k/l — фокус, n — новая панель, x — закрыть
t               Tab      n — новая вкладка, h/l — переключение, x — закрыть
r               Resize   h/j/k/l — изменить размер
m               Move     h/j/k/l — переместить панель
s               Scroll   e — открыть scrollback в $EDITOR
o               Session  d — detach, w — session manager
```

В момент входа в режим встроенный `mode_hints_when_bars_hidden` рисует
всплывающее окно со списком клавиш; после следующей клавиши оно обновляется под
новый режим. Это нативная which-key-механика zellij: сторонние wasm-плагины,
permissions и сборка не нужны.

`Ctrl-g` забирается zellij, поэтому fish-биндинг `Ctrl-g` (cancel) внутри
zellij недоступен; в locked-режиме остальные клавиши, включая `Ctrl-p/n/s`,
уходят в fish как обычно.

Detach: `Ctrl-g`, `o`, `d`. Новая вкладка: `Ctrl-g`, `t`, `n`.

## Тема: ANSI-палитра терминала

Тема `dotfiles` в `zellij/config.kdl` задана **только индексами 0–15**, без
RGB-значений. Zellij печатает `38;5;N` / `48;5;N`, поэтому hints, floating
рамки и выделение берут цвета из текущей палитры kitty/foot. При смене
dark/light терминал перекрашивает их сам: отдельного хука в
`wayland/theme-hooks.d/` нет.

`theme "dotfiles"` фиксирует тему, чтобы встроенный auto-switch zellij не
подменил её на `default`/`default-light`. `terminal_colors` не задаём: они
нужны только встроенному `zellij terminal`, а не обычной сессии.

## Проверка

```sh
zellij --config zellij/config.kdl setup --check   # CONFIG FILE: Well defined.
zellij -s bare                                     # панели без рамок и баров
# Ctrl-g -> окно с Pane/Tab/Resize/...; p -> клавиши Pane-режима
```

`./install/verify.sh` проверяет симлинк, парсер конфига и то, что ключевые
bare-UI опции не потерялись.
