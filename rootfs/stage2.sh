#!/bin/bash
# stage2.sh ROOT REPO ASSETS PKGCACHE : install packages from the cache, build userspace parts, configure. Runs inside ns/enter.sh.
set -euo pipefail
R=$1; repo=$2; A=$3; cache=$4; here=$(cd "$(dirname "$0")" && pwd); . "$here/common.sh"
want=${STAGES:-pkgs build config}
has() { case " $want " in *" $1 "*) return 0;; esac; return 1; }
if has pkgs; then
	# Windows cannot store ':' in file names, so the downloader wrote __COLON__
	for f in "$cache"/*.pkg.tar.*; do n=${f##*/}; n=${n//__COLON__/:}; [ -e "$R/var/cache/pacman/pkg/$n" ] || cp "$f" "$R/var/cache/pacman/pkg/$n"; done; echo "cache filled"
	ch pacman -Su --noconfirm --needed $(cat "$cache/pkgs.txt")
	echo "installed: $(ch pacman -Qq | wc -l) packages"; echo PKGS-OK
fi
if has build; then
	mkdir -p "$R/tmp/b"; cp -r "$A"/src/{hexagonrpc,vadrv,fprintd,devauth} "$R/tmp/b/"
	ch sh -ec 'cd /tmp/b/hexagonrpc; meson setup o --prefix=/usr/local --buildtype=release >/dev/null; ninja -C o; install -Dm755 o/hexagonrpcd/hexagonrpcd /usr/local/bin/hexagonrpcd; cp -a o/libhexagonrpc/libhexagonrpc.so* /usr/local/lib/ 2>/dev/null || true; echo /usr/local/lib > /etc/ld.so.conf.d/local.conf; ldconfig; ldd /usr/local/bin/hexagonrpcd'
	ch sh -ec 'cd /tmp/b/vadrv; meson setup o --prefix=/usr --libdir=lib --buildtype=release -Dcdsp_vpp=disabled; ninja -C o; ninja -C o install; ls -la /usr/lib/dri/*qcom*; ! ldd /usr/lib/dri/qcom_drv_video.so | grep "not found"'
	ch sh -ec 'cd /tmp/b; gcc -O2 -Wall -o /usr/local/bin/muyu-fprintd fprintd/muyu-fprintd.c -Idevauth/minkipc -Idevauth/idl -Ldevauth/libs -lrpmbservice -lminkadaptor -lqcomtee -lqcbor -lsystemd -lpthread; ls -la /usr/local/bin/muyu-fprintd'
	echo BUILD-OK
fi
has config || exit 0
i() { install -D -m "$1" "$2" "$R$3"; }
# --- identity, locale, users
echo muyu-arch > "$R/etc/hostname"; printf '127.0.0.1 localhost muyu-arch\n::1 localhost\n' > "$R/etc/hosts"
sed -i 's/^#\(en_US.UTF-8\|zh_CN.UTF-8\)/\1/' "$R/etc/locale.gen"; ch locale-gen >/dev/null; echo LANG=zh_CN.UTF-8 > "$R/etc/locale.conf"; ln -sf /usr/share/zoneinfo/Asia/Shanghai "$R/etc/localtime"
ch id alarm >/dev/null 2>&1 && ch userdel -r alarm 2>/dev/null || true
ch id muyu >/dev/null 2>&1 || ch useradd -m -G wheel,video,audio,input,render -s /bin/bash muyu
# a random first password instead of the well-known muyu/muyu; written next to the image for the owner
[ -s "$A/password.txt" ] || (set +o pipefail; tr -dc 'a-hjkmnp-z2-9' < /dev/urandom | head -c 10 > "$A/password.txt")
printf 'muyu:%s\n' "$(cat "$A/password.txt")" | ch chpasswd; ch passwd -l root >/dev/null
echo '%wheel ALL=(ALL:ALL) ALL' > "$R/etc/sudoers.d/10-wheel"; echo 'muyu ALL=(root) NOPASSWD: /usr/local/sbin/muyu-to-hyperos' > "$R/etc/sudoers.d/20-muyu-switch"; chmod 440 "$R"/etc/sudoers.d/*; ch visudo -c >/dev/null
: > "$R/etc/machine-id"; rm -f "$R"/etc/ssh/ssh_host_*
printf 'LABEL=MUYU_LINUX / ext4 rw,noatime,x-systemd.growfs 0 1\n' > "$R/etc/fstab"
# ssh: reachable only over the USB cable until the owner changes the password
mkdir -p "$R/etc/ssh/sshd_config.d"; printf 'ListenAddress 172.16.42.1\nPermitRootLogin no\n' > "$R/etc/ssh/sshd_config.d/10-usb-only.conf"
mkdir -p "$R/etc/systemd/system/sshd.service.d"; printf '[Unit]\nAfter=muyu-usb.service\nWants=muyu-usb.service\n[Service]\nRestart=on-failure\nRestartSec=5\n' > "$R/etc/systemd/system/sshd.service.d/usb.conf"; echo net.ipv4.ip_nonlocal_bind=1 > "$R/etc/sysctl.d/80-muyu.conf"
# --- kernel modules, firmware, sensors, audio
tar --zstd -xf "$A/modules.tar.zst" -C "$R/usr" --no-same-owner; k=$(ls "$R/usr/lib/modules" | grep muyu-dual); ch depmod "$k"
mkdir -p "$R/usr/lib/firmware"; cp -a --no-preserve=ownership "$A/firmware/." "$R/usr/lib/firmware/"; chmod -R u+rwX,go+rX "$R/usr/lib/firmware"; i 644 "$A/Xiaomi-Pad-7-Pro-tplg.bin" /usr/lib/firmware/Xiaomi-Pad-7-Pro-tplg.bin
mkdir -p "$R/usr/share/qcom/sm8635/xiaomi"; cp -a --no-preserve=ownership "$A/sensors/muyu" "$R/usr/share/qcom/sm8635/xiaomi/"; chmod -R u+rwX,go+rX "$R/usr/share/qcom"; i 644 "$repo/rootfs/sensors/81-muyu-ssc-sensors.rules" /etc/udev/rules.d/81-muyu-ssc-sensors.rules; i 644 "$repo/rootfs/sensors/hexagonrpcd-muyu.service" /etc/systemd/system/hexagonrpcd-muyu.service
u=/usr/share/alsa/ucm2; i 644 "$repo/rootfs/ucm2/HiFi.conf" $u/Qualcomm/sm8650/Xiaomi-Pad-7-Pro/HiFi.conf; i 644 "$repo/rootfs/ucm2/Xiaomi-Pad-7-Pro.conf" $u/Qualcomm/sm8650/Xiaomi-Pad-7-Pro/Xiaomi-Pad-7-Pro.conf
mkdir -p "$R$u/conf.d/sm8650"; ln -sf ../../Qualcomm/sm8650/Xiaomi-Pad-7-Pro/Xiaomi-Pad-7-Pro.conf "$R$u/conf.d/sm8650/Xiaomi-Pad-7-Pro.conf"; i 644 "$repo/rootfs/ucm2/50-muyu-q6apm.conf" /etc/wireplumber/wireplumber.conf.d/50-muyu-q6apm.conf
# --- touch, camera, keyboard, pen, power, fingerprint
i 644 "$repo/rootfs/99-muyu-touch-offset.rules" /etc/udev/rules.d/99-muyu-touch-offset.rules; i 644 "$repo/rootfs/camera/90-muyu-camera.rules" /etc/udev/rules.d/90-muyu-camera.rules
i 755 "$repo/rootfs/muyu-resume-watchdog.sh" /usr/lib/systemd/system-sleep/muyu-bt-resume; i 755 "$A/arm64/xiaomi_devauth" /usr/local/bin/xiaomi_devauth
i 755 "$repo/dualboot/focus_pen_ble.py" /usr/local/bin/focus_pen_ble.py; i 755 "$repo/rootfs/pen_charger/muyu-pen-charger.py" /usr/local/bin/muyu-pen-charger.py; i 755 "$repo/rootfs/power_mode/muyu-power-mode.py" /usr/local/bin/muyu-power-mode.py
i 644 "$repo/rootfs/power_mode/muyu-power-mode.service" /etc/systemd/system/muyu-power-mode.service; for p in pen_charger/org.muyu.pencharger power_mode/org.muyu.powermode; do mkdir -p "$R/usr/share/plasma/plasmoids"; cp -r --no-preserve=ownership "$repo/rootfs/$p" "$R/usr/share/plasma/plasmoids/"; done
i 644 "$repo/rootfs/keyd/xiaomi-keyboard.conf" /etc/keyd/xiaomi-keyboard.conf; i 644 "$repo/userspace/muyu-fprintd/fprintd.service" /usr/share/muyu/fprintd-experimental.service
i 755 "$A/arm64/slotctl" /usr/local/sbin/slotctl; cp -r "$here/overlay/." "$R/"
# the same permissions whatever umask the repository was cloned with
(cd "$here/overlay"; find . -mindepth 1 ! -type l -print0) | (cd "$R"; xargs -0 chmod go+rX)
chmod 600 "$R"/etc/NetworkManager/system-connections/*.nmconnection; chmod 755 "$R"/usr/local/sbin/*; chmod -R go+rX "$R/usr/share/plasma" "$R/usr/local" "$R/usr/share/muyu" "$R/usr/lib/firefox/browser/defaults" "$R/etc/systemd" "$R/etc/udev"
for f in power_mode:muyu-power-mode pen_charger:muyu-pen-charger; do python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$R/usr/local/bin/${f#*:}.py"; done
chmod 755 "$R"/usr/local/bin/kamoso "$R"/usr/local/bin/plasma-keyboard "$R"/usr/local/lib/muyu-keyboard/plasma-keyboard "$R"/usr/local/lib/muyu-kamoso/kamoso "$R"/usr/local/src/*/build.sh "$R"/usr/lib/systemd/system-sleep/muyu-bt-resume
# patched libcamera (usr/local/src/muyu-libcamera), found first through /etc/ld.so.conf.d/00-muyu-libcamera.conf
mkdir -p "$R/usr/local/share/libcamera"; ln -sfn /usr/share/libcamera/ipa "$R/usr/local/share/libcamera/ipa"	# where that library looks for its settings
tar -xzf "$R/usr/local/src/muyu-libcamera/built-files.tgz" -C "$R" --no-same-owner usr/local/lib/muyu-libcamera
ch /usr/local/src/muyu-gpumon/build.sh
mkdir -p "$R"/home/muyu/{Documents,Downloads,Music,Pictures,Public,Templates,Videos}
chroot "$R" chown -R muyu:muyu /home/muyu
svc="systemd-resolved NetworkManager bluetooth sshd sddm muyu-usb muyu-zram muyu-kb-auth muyu-sensors-import muyu-slot-ok muyu-pen-charger muyu-power-mode hexagonrpcd-muyu iio-sensor-proxy"; [ -e "$R/usr/lib/systemd/system/keyd.service" ] && svc="$svc keyd"
for s in $svc; do ch systemctl enable "$s" >/dev/null 2>&1 && echo "enabled $s" || echo "NOT ENABLED $s"; done
ch sh -c 'systemd-analyze verify --man=no /etc/systemd/system/*.service 2>&1 | head'
rm -rf "$R/var/cache/pacman/pkg/"*
# caches were built by the package hooks; without these stamps the first start rebuilds them all
ch ldconfig; ch systemd-hwdb update; ch journalctl --update-catalog; touch "$R/usr"; sleep 1; touch "$R/etc/.updated" "$R/var/.updated"
# during the build this was a copy of the build host's file
rm -f "$R/etc/resolv.conf"; ln -s /run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"; echo CONFIG-OK
