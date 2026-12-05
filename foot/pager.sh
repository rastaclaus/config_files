#!/usr/bin/env bash
#
# Пейджер истории foot: аналог scrollback_pager из kitty/kitty.conf. Вызывается
# из foot.ini как pipe-scrollback=[~/.config/foot/pager.sh] Control+Shift+Page_Up.
#
# foot отдаёт скроллбак в stdin pipe-процесса, но сам процесс запускается БЕЗ
# терминала. Поэтому два шага:
#   1) без аргументов (вызов из foot): слить stdin во временный файл и открыть
#      новое окно foot, которое перезапустит этот же скрипт с --view;
#   2) --view <file>: внутри pty нового окна запустить nvim по kitty-рецепту
#      (nvim 0.12+): скроллбак приезжает через stdin (argv «-»), буфер
#      показывается через nvim_open_term, поэтому ANSI-цвета, поиск / и
#      навигация работают как в обычном nvim. q = ZQ выходит без сохранения,
#      eventignore=FileType отключает ftplugin для pager-буфера.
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

f="$(mktemp)"
cat - > "$f"
# Обычный инстанс foot (не footclient): своя палитра из foot.ini, тема
# переключается хуком 23-foot.sh вместе с остальными окнами. Файл удалит
# --view-ветка после выхода nvim; если окно не открылось — подчищаем здесь.
foot "$0" --view "$f" || rm -f "$f"