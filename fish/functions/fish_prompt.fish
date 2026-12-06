function fish_prompt
        set -l last_status $status
        functions -q __dotfiles_apply_theme; and __dotfiles_apply_theme
    
        set -l normal (set_color normal)
        set -l usercolor (set_color $fish_color_user)
    
        set -l delim " \$ "
        # If we don't have unicode use a simpler delimiter
        string match -qi "*.utf-8" -- $LANG $LC_CTYPE $LC_ALL; or set delim ">"
    
        fish_is_root_user; and set delim "#"
    
        set -l cwd (set_color $fish_color_cwd)
        # if command -sq cksum
        #         # randomized cwd color
        #         # We hash the physical PWD and turn that into a color. That means directories (usually) get different colors,
        #         # but every directory always gets the same color. It's deterministic.
        #         # We use cksum because 1. it's fast, 2. it's in POSIX, so it should be available everywhere.
        #         set -l shas (pwd -P | cksum | string split -f1 ' ' | math --base=hex | string sub -s 3 | string pad -c 0 -w 6 | string match -ra ..)
        #         set -l col 0x$shas[1..3]
        #
        #         # If the (simplified idea of) luminance is below 120 (out of 255), add some more.
        #         # (this runs at most twice because we add 60)
        #         while test (math 0.2126 x $col[1] + 0.7152 x $col[2] + 0.0722 x $col[3]) -lt 120
        #                 set col[1] (math --base=hex "min(255, $col[1] + 60)")
        #                 set col[2] (math --base=hex "min(255, $col[2] + 60)")
        #                 set col[3] (math --base=hex "min(255, $col[3] + 60)")
        #         end
        #         set -l col (string replace 0x '' $col | string pad -c 0 -w 2 | string join "")
        #
        #         set cwd (set_color $col)
        # end
    
        # Prompt status only if it's not 0
        set -l prompt_status
        test $last_status -ne 0; and set prompt_status (set_color $fish_color_status)"[$last_status]$normal"
    
        # Only show host if in SSH or container.
        # Cache only the slow detection, not the rendered string: the colors
        # follow the theme, so they must be resolved on every prompt. Baking
        # set_color output into a global cache froze the host color until fish
        # was restarted (visible in SSH after theme-switch).
        if not set -q prompt_show_host
                set -g prompt_show_host 0
                if set -q SSH_TTY
                        or begin
                                command -sq systemd-detect-virt
                                and systemd-detect-virt -q
                        end
                        set -g prompt_show_host 1
                end
        end
    
        # Build host/user prefix on every prompt: colors must track the theme.
        set -l prompt_host ""
        if test "$prompt_show_host" = 1
                set prompt_host $usercolor$USER$normal@(set_color $fish_color_host)$hostname$normal":"
        end

        # Внутри сессии zmx показываем её имя (переменную выставляет zmx attach).
        # Цвет автосuggestions — приглушённый, чтобы не спорил с user@host.
        set -l prompt_zmx
        if set -q ZMX_SESSION
                set -a prompt_zmx (set_color $fish_color_autosuggestion)"[$ZMX_SESSION]"$normal " "
        end

        # Внутри zellij показываем имя сессии и id панели. Zellij 0.46.1
        # экспортирует в shell каждой панели ZELLIJ_SESSION_NAME и
        # ZELLIJ_PANE_ID (число), поэтому отдельный хук или вызов zellij на
        # каждый prompt не нужен. Цвет как у zmx.
        set -l zellij_label
        if set -q ZELLIJ_SESSION_NAME; and test -n "$ZELLIJ_SESSION_NAME"
                set zellij_label $ZELLIJ_SESSION_NAME
        end
        if set -q ZELLIJ_PANE_ID; and test -n "$ZELLIJ_PANE_ID"
                if test -n "$zellij_label"
                        set zellij_label "$zellij_label:$ZELLIJ_PANE_ID"
                else
                        # Панель без имени сессии не бывает, но не теряем id.
                        set zellij_label "#$ZELLIJ_PANE_ID"
                end
        end
        set -l prompt_zellij
        if test -n "$zellij_label"
                set -a prompt_zellij (set_color $fish_color_autosuggestion)"[zj:$zellij_label]"$normal " "
        end

        # Shorten pwd if prompt is too long
        set -l pwd (prompt_pwd)

        echo -n -s $prompt_zmx $prompt_zellij $prompt_host $cwd $pwd $normal $prompt_status $delim
end
