# Пейджер истории foot в текущем окне (Ctrl+Shift+H).
#
# foot не умеет запускать pipe-команду в pty, поэтому nvim из pipe-scrollback
# не может занять окно. foot/pager.sh находит эту fish по дереву процессов и
# посылает SIGURG; обработчик ниже уже работает в pty и показывает историю
# поверх текущего окна. SIGURG выбран из-за действия по умолчанию «ignore»:
# старые сессии без этого файла (и не fish) не завершатся.
#
# Файл с историей: $XDG_RUNTIME_DIR/foot-pager/<fish_pid>.txt (см. pager.sh).
# Имя по pid fish — у каждого окна свой запрос, окна не мешают друг другу.
if status is-interactive
    function __foot_scrollback_pager --on-signal URG \
        --description 'foot: scrollback в nvim в текущем окне'
        set -l dir $HOME/.cache/foot-pager
        test -n "$XDG_RUNTIME_DIR"; and set dir $XDG_RUNTIME_DIR/foot-pager
        set -l f $dir/{$fish_pid}.txt
        test -r $f; or return
        command $HOME/.config/foot/pager.sh --view $f
        command rm -f $f
        # nvim выходит, оставив свою форму курсора (в normal mode — block).
        # Для команды из обработчика fish не получает fish_postexec, поэтому
        # возвращаем форму текущего vi-режима вручную (в insert — beam).
        if functions -q fish_vi_cursor_handle
            fish_vi_cursor_handle
        end
    end
end
