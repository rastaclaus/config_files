#!/usr/bin/env bash
#
# Пейджер истории foot: аналог scrollback_pager из kitty/kitty.conf. Вызывается
# из foot.ini как pipe-scrollback=[... pager.sh] Control+Shift+h.
#
# foot отдаёт скроллбак в stdin pipe-процесса, но запускает процесс БЕЗ pty,
# поэтому nvim не может занять окно напрямую. Пути два:
#
#   1) основной — попросить fish, которая уже работает в этом окне foot,
#      выполнить пейджер. Скрипт находит её по дереву процессов (foot →
#      единственный потомок fish с pty), кладёт историю в
#      $XDG_RUNTIME_DIR/foot-pager/<fish_pid>.txt и посылает SIGURG.
#      Обработчик __foot_scrollback_pager в fish/conf.d/foot-pager.fish
#      запускает этот же скрипт с --view уже в pty текущего окна. SIGURG
#      выбран потому, что его действие по умолчанию — игнорировать: старые
#      fish без обработчика (и вообще не fish) не завершатся.
#
#   2) запасной — если свободной foreground-fish в окне нет (работает
#      zellij/tmux/nvim/ssh, шелл не fish, это foot --server, окно без pty),
#      открыть новое окно foot и показать историю там. Это прежнее поведение.
#      В ssh-сессии иначе нельзя: удалённая fish живёт на другой машине, за
#      ssh-клиентом, и локальный scrollback ей недоступен.
#
# --view <file> выполняется уже внутри pty: kitty-рецепт nvim_open_term
# (nvim 0.12+). ANSI-цвета, поиск / и навигация работают; q = ZQ выходит без
# сохранения, временный файл удаляется после выхода. eventignore=FileType
# отключает ftplugin для pager-буфера.
#
# Отличие от kitty: у pipe-scrollback нет INPUT_LINE_NUMBER — позиция текущего
# скролла не передаётся, nvim открывает историю с начала файла.
set -euo pipefail

if [[ ${1:-} == --view ]]; then
    f="${2:?usage: pager.sh --view <file>}"
    trap 'rm -f "$f"' EXIT
    # Без exec: exec заменил бы шелл и trap EXIT не сработал бы — временный
    # файл остался бы навсегда.
    nvim \
        --cmd 'set eventignore=FileType' \
        +'nnoremap q ZQ' \
        +'call nvim_open_term(0, {})' \
        +'set nomodified nolist' \
        - < "$f"
    # Выход из ветки: без него скрипт проваливается в код ниже и начинает
    # ждать stdin в `cat -`.
    exit 0
fi

# Запросы к fish: у каждого окна свой файл, имя — pid fish. Каталог должен
# совпадать с fish/conf.d/foot-pager.fish.
umask 077
dir="${XDG_RUNTIME_DIR:-$HOME/.cache}/foot-pager"
mkdir -p "$dir"

# pid ближайшего предка foot. pipe-команду спавнит сам foot, но идём вверх по
# цепочке: на случай sh -c/обёрток и различий между версиями.
find_foot() {
    local pid=$PPID comm
    while [[ $pid -gt 1 ]]; do
        comm=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
        [[ $comm == foot ]] && { printf '%s\n' "$pid"; return 0; }
        pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
        [[ -n $pid ]] || return 1
    done
    return 1
}

# Шелл окна: прямой потомок foot с управляющим pty. Берём только fish — у неё
# есть обработчик SIGURG. Если fish-потомков несколько (foot --server с
# несколькими клиентами), не угадываем, какое окно наше, и уходим в fallback.
find_fish() {
    local foot_pid=$1 p comm tty found=""
    for p in $(ps -o pid= --ppid "$foot_pid" 2>/dev/null); do
        comm=$(ps -o comm= -p "$p" 2>/dev/null) || continue
        [[ $comm == fish ]] || continue
        tty=$(ps -o tty= -p "$p" 2>/dev/null | tr -d ' ')
        [[ -n $tty && $tty != '?' ]] || continue
        [[ -n $found ]] && return 1
        found=$p
    done
    [[ -n $found ]] || return 1
    printf '%s\n' "$found"
}

# fish должна быть foreground-группой: иначе в окне работает команда (zellij,
# tmux, nvim, ...) и отбирать у неё tty нельзя. В /proc/<pid>/stat после
# «pid (comm) » поля идут так: state ppid pgrp session tty_nr tpgid.
fish_is_foreground() {
    local pid=$1 stat rest state ppid pgrp session tty_nr tpgid
    stat=$(cat "/proc/$pid/stat" 2>/dev/null) || return 1
    rest=${stat##*) }
    read -r state ppid pgrp session tty_nr tpgid _ <<< "$rest"
    [[ $pgrp == "$tpgid" ]]
}

if foot_pid=$(find_foot) && fish_pid=$(find_fish "$foot_pid"); then
    target="$dir/$fish_pid.txt"
    f="$target.tmp.$$"
    # Сначала всегда дочитываем stdin: иначе foot может получить EPIPE.
    cat - > "$f"
    # Пейджер уже открыт в этом окне: не копим отложенные сигналы, иначе
    # после выхода nvim сразу откроется второй. Проверяем до foreground:
    # пока обработчик держит nvim, fish может быть и не foreground-группой,
    # и без этой проверки мы бы открыли лишнее окно.
    if pgrep -P "$fish_pid" -f 'foot/pager\.sh --view' >/dev/null 2>&1; then
        rm -f "$f"
        exit 0
    fi

    if fish_is_foreground "$fish_pid"; then
        mv -f "$f" "$target"
        if kill -s URG "$fish_pid" 2>/dev/null; then
            # Дальше всё делает fish-обработчик в текущем окне; файл он
            # удалит после выхода nvim (trap в --view-ветке).
            exit 0
        fi
        # fish умерла между поиском и сигналом — показываем в новом окне.
        f="$target"
    fi
    # fish занята foreground-командой (zellij/tmux/nvim/...) — ниже fallback
    # откроет отдельное окно; $f остаётся временным файлом с историей.
else
    f="$(mktemp)"
    cat - > "$f"
fi

# Запасной путь: отдельное окно foot. Обычный инстанс (не footclient): своя
# палитра из foot.ini, тема переключается хуком 23-foot.sh вместе с
# остальными окнами. Файл удалит --view-ветка после выхода nvim; если окно не
# открылось — подчищаем здесь.
foot "$(readlink -f "$0")" --view "$f" || rm -f "$f"
