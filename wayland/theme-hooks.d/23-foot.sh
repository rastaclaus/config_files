#!/usr/bin/env bash
#
# Foot: переключить палитру сигналами SIGUSR1 (dark) / SIGUSR2 (light).
#
# В отличие от kitty foot не следит за xdg-desktop-portal сам: секции
# [colors-dark]/[colors-light] из foot.ini переключаются только сигналом или
# биндом color-theme-*. Поэтому хук здесь — основной механизм авто-темы, а не
# страховка, как 22-kitty.sh. Открытые окна перекрашиваются без перезапуска;
# foot --server (если когда-нибудь заведём) переключит все клиенты разом.
#
# Сигнал только меняет тему, конфиг на лету foot не перечитывает: правки
# foot.ini/палитр подхватываются новыми окнами (или перезапуском старых).
set -euo pipefail

# shellcheck source=wayland/theme-hook-lib.sh
REPO="${REPO:-$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)}"
. "$REPO/wayland/theme-hook-lib.sh"

mode="${1:?usage: $0 dark|light}"

theme_have foot || exit 0
theme_running foot || exit 0

case "$mode" in
    dark)  sig=USR1 ;;
    light) sig=USR2 ;;
esac

pkill "-$sig" -x foot 2>/dev/null || true
theme_log "foot: SIG$sig ($mode)"