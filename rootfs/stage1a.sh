#!/bin/bash
# stage1a.sh ROOT OUTDIR: prepare pacman, sync databases, write the list of package URLs
set -euo pipefail
R=$1; out=$2; . "$(dirname "$0")/common.sh"
echo 'Server = https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm/$arch/$repo' > "$R/etc/pacman.d/mirrorlist"
c="$R/etc/pacman.conf"; sed -i 's/^CheckSpace/#CheckSpace/; s/^#DisableSandbox$/DisableSandbox/' "$c"; grep -q '^DisableSandbox' "$c" || sed -i '/^\[options\]/a DisableSandbox' "$c"
[ -e "$R/etc/pacman.d/gnupg/.muyu-ok" ] || { ch pacman-key --init; ch pacman-key --populate archlinuxarm; touch "$R/etc/pacman.d/gnupg/.muyu-ok"; }
for p in $(ch pacman -Qq | grep -E '^(linux-aarch64|linux-firmware.*)$'); do ch pacman -Rdd --noconfirm "$p"; done
ch pacman -Sy
ok=; no=; for p in $PKGS $OPT; do if ch pacman -Si "$p" >/dev/null 2>&1; then ok="$ok $p"; else no="$no $p"; fi; done
echo "$ok" > "$out/pkgs.txt"; echo "NOT-IN-REPO:$no"
ch pacman -Sup --noconfirm --needed $ok 2>/dev/null | grep '^http' | sort -u > "$out/urls.txt"
ch pacman -Sup --noconfirm --needed --print-format '%s' $ok 2>/dev/null | awk '/^[0-9]+$/{s+=$1}END{printf "download bytes %d\n",s}'
wc -l < "$out/urls.txt"; echo STAGE1A-OK
