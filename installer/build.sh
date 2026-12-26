#!/bin/bash
# build.sh OUT BASE_INITRAMFS SPLITDATA ANDROID_SLOT LINUX_SLOT
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); [ ! -e "$1" ]; [[ $4$5 == ab || $4$5 == ba ]]; cp -a "$2" "$1"; rm -f "$1/init" "$1/bin/rebootarg" "$1/bin/bootmenu"; mkdir -p "$1/etc"
for c in blockdev dd httpd udhcpd ip head rm mv cp ln cut sort wc sha256sum gunzip rmdir printf; do ln -sf busybox "$1/bin/$c"; done
install -m755 "$here/init" "$1/init"; install -m755 "$here/do.cgi" "$here/../probe/part.cgi" "$1/bin/"; install -m755 "$3" "$1/bin/splitdata"
printf 'A=%s\nL=%s\n' "$4" "$5" > "$1/etc/slots.sh"; echo "android=$4 linux=$5" > "$1/etc/slots"
printf 'start 172.16.42.2\nend 172.16.42.9\ninterface usb0\nlease_file /run/leases\nopt subnet 255.255.255.0\nopt lease 86400\n' > "$1/etc/udhcpd.conf"
