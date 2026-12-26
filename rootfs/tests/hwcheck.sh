#!/bin/bash
# hwcheck.sh: read-only look at the hardware from inside Linux on the tablet (run as root). No sound, no connection to any network.
export LANG=C.UTF-8; h() { echo; echo "== $*"; }
h system; uname -r; cat /proc/device-tree/model; echo; echo "state $(systemctl is-system-running)"; systemctl list-units --failed --no-legend --plain; systemd-analyze time 2>/dev/null | head -1; df -h / | tail -1; free -h | sed -n 2p; swapon --noheadings | head -2
h desktop; loginctl list-sessions --no-legend; pgrep -a 'kwin_wayland|plasmashell|sddm|maliit' | cut -c1-120; cat /sys/class/drm/card*-*/status | sort | uniq -c; cat /sys/class/drm/card*-DSI*/modes 2>/dev/null | head -2
h gpu; ls /dev/dri; dmesg | grep -iE 'adreno|a6xx|gmu|zap' | tail -5
h input; grep -h '^N: Name' /proc/bus/input/devices | sort | uniq -c
h wifi; ip -br link; nmcli -t -f DEVICE,TYPE,STATE dev; nmcli -t -f SSID dev wifi list --rescan yes 2>/dev/null | grep -c . | sed 's/^/networks seen: /'
h bluetooth; rfkill list 2>/dev/null; bluetoothctl show 2>/dev/null | grep -E 'Powered|Controller' | sed -E 's/([0-9A-F]{2}:){5}/xx:/'
h sound; cat /proc/asound/cards; aplay -l 2>/dev/null | grep -c ^card; arecord -l 2>/dev/null | grep -c ^card
h camera; ls /dev/video* /dev/media* 2>/dev/null | wc -l; command -v cam >/dev/null && timeout 20 cam -l 2>&1 | tail -6
h sensors; for d in /sys/bus/iio/devices/iio:device*; do cat $d/name; done 2>/dev/null; systemctl is-active hexagonrpcd-muyu iio-sensor-proxy; timeout 6 monitor-sensor 2>/dev/null | head -8
h power; for p in /sys/class/power_supply/*; do echo "${p##*/} $(cat $p/status $p/capacity $p/online $p/current_now $p/voltage_now 2>/dev/null | tr '\n' ' ')"; done; cat /sys/power/mem_sleep
h coprocessors; for r in /sys/class/remoteproc/*; do echo "$(cat $r/name) $(cat $r/state)"; done
h usb; cat /sys/class/usb_role/*/role /sys/class/typec/port0/{data_role,power_role,orientation} 2>/dev/null | tr '\n' ' '
h video; ls /dev/video* 2>/dev/null | tr '\n' ' '; command -v vainfo >/dev/null && vainfo 2>/dev/null | grep -c VAEntrypoint
h ir; ls /dev/lirc* 2>/dev/null
h temperature; for z in /sys/class/thermal/thermal_zone*; do echo "$(cat $z/temp 2>/dev/null)"; done | sort -n | tail -1
h kernel_errors; dmesg --level=err,crit,alert,emerg | cut -c1-170 | sort -k2 | uniq -c -f1 | head -40; dmesg | grep -cE 'WARNING:|BUG:|Oops'
