#!/bin/bash
# build.sh OUT BASE_INITRAMFS   (BASE = output of ../initramfs/build.sh, reuses its tools and firmware)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); [ ! -e "$1" ]; cp -a "$2" "$1"; rm -f "$1/init"; mkdir -p "$1/etc"
for c in blockdev dd httpd udhcpd ip head rm mv cp ln cut; do ln -sf busybox "$1/bin/$c"; done
install -m755 "$here/init" "$1/init"; install -m755 "$here/part.cgi" "$1/bin/part.cgi"
rm -f "$1/bin/rebootarg"
printf 'start 172.16.42.2\nend 172.16.42.9\ninterface usb0\nlease_file /run/leases\nopt subnet 255.255.255.0\nopt lease 86400\n' > "$1/etc/udhcpd.conf"
