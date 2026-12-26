#!/bin/sh
# /cgi-bin/do?STEP&ARGS   Steps: pairs | plan&GiB | split&GiB&ERASE-ANDROID-DATA | undo (body = gpt-old.bin) | chunk&INDEX&SHA256 (gzip body)
#   sync | linuxboot&SHA256 (body = boot image) | activate | android | reboot
# Every write goes to an inactive-slot partition or to "linux", is read back, and needs its earlier steps.
export PATH=/bin:/sbin
. /etc/slots.sh		# A=android slot, L=linux slot
list() { for b in /sys/class/block/sd*; do p=$(sed -n 's/^PARTNAME=//p' $b/uevent); [ -n "$p" ] && echo "$p ${b##*/} $(( $(cat $b/size) * 512 ))"; done > /www/partitions.new; mv /www/partitions.new /www/partitions.txt
	for d in /sys/class/block/sd?; do k=${d##*/}; dd if=/dev/$k bs=4096 count=12 of=/www/gpt_$k.bin 2>/dev/null; done; }
if [ "$1" = list ]; then list; exit; fi
printf 'Content-Type: text/plain\r\n\r\n'
die() { echo "ERROR: $*"; exit 1; }
mkdir /run/lock 2>/dev/null || die "another step is running"
trap 'for b in /sys/class/block/sd*; do blockdev --setro "/dev/${b##*/}" 2>/dev/null; done; rmdir /run/lock' EXIT
dev() { set -- $(grep "^$1 " /www/partitions.txt); [ "$#" = 3 ] && echo "$2 $3"; }
disk() { echo "${1%%[0-9]*}"; }
rw() { blockdev --setrw "/dev/$(disk $1)" && blockdev --setrw "/dev/$1"; }
sum() { set -- $(sha256sum "$1"); echo "$1"; }
pairs() { sed -n "s/^\([a-z0-9_]*\)_$A .*/\1/p" /www/partitions.txt | sort | while read -r p; do grep -q "^${p}_$L " /www/partitions.txt && echo "$p"; done; }
IFS='&'; set -- $QUERY_STRING; unset IFS; step=$1; a=$2; b=$3
case $a$b in *[!A-Za-z0-9-]*) die "bad argument";; esac
[ "$(slotctl show | sed -n "s/^boot_$A: .*active=\([01]\).*/\1/p")" = 1 ] || case $step in pairs|android|reboot) ;; *) die "slot $A is not the active one";; esac
case $step in
pairs)	for p in $(pairs); do set -- $(dev ${p}_$A) $(dev ${p}_$L); x=$(sum /dev/$1); y=$(sum /dev/$3); [ $x = $y ] && r=same || r=DIFFERENT; echo "$p $2 $4 $r $x $y"; done; echo OK;;
plan)	splitdata plan "$a" && echo OK;;
split)	[ "$b" = ERASE-ANDROID-DATA ] || die "confirmation missing"
	set -- $(dev userdata); [ -n "$1" ] || die "no userdata"; rw $1; blockdev --setrw /dev/$(disk $1)
	rm -f /run/gpt-old.bin; splitdata apply "$a" /run/gpt-old.bin || die "split failed"
	cp /run/gpt-old.bin /www/gpt-old.bin; sleep 1; list; dev linux | grep -q . || die "table written, but the kernel does not see it yet: restart the installer"; echo OK;;
undo)	# body = gpt-old.bin saved by split; splitdata checks that it belongs to this disk
	cat > /run/undo.bin; [ -s /run/undo.bin ] || die "no saved table sent"; set -- $(dev userdata); rw $1; splitdata undo /run/undo.bin || die "undo failed"; sleep 1; list; echo OK;;
chunk)	set -- $(dev linux); d=$1; [ -n "$d" ] || die "no linux partition"; case $a in ''|*[!0-9]*) die "bad index";; esac
	[ $(( (a+1) * 268435456 )) -le "$2" ] || die "beyond the partition"; rw $d
	gunzip -c | dd of=/dev/$d bs=1M seek=$((a*256)) conv=notrunc,fsync iflag=fullblock 2>/dev/null || die "write failed"
	echo 3 > /proc/sys/vm/drop_caches; x=$(dd if=/dev/$d bs=1M skip=$((a*256)) count=256 2>/dev/null | sha256sum); [ "${x%% *}" = "$b" ] || die "chunk $a differs after writing"
	echo "$a" >> /run/chunks; echo OK;;
sync)	# make the linux slot's firmware identical to the running, known-good slot
	for p in $(pairs); do [ $p = boot ] && continue
		set -- $(dev ${p}_$A) $(dev ${p}_$L); [ "$2" = "$4" ] || die "$p: sizes differ"
		x=$(sum /dev/$1); [ $x = $(sum /dev/$3) ] && { echo "$p already identical"; continue; }
		mounted=$(grep -c "^/dev/$3 " /proc/mounts); [ "$mounted" = 0 ] || die "$p is mounted"
		rw $3; dd if=/dev/$1 of=/dev/$3 bs=1M conv=fsync 2>/dev/null || die "$p: write failed"
		echo 3 > /proc/sys/vm/drop_caches; [ $x = $(sum /dev/$3) ] || die "$p differs after writing"; echo "$p copied"; done
	: > /run/synced; echo OK;;
linuxboot) [ -e /run/synced ] || die "run sync first"; set -- $(dev boot_$L); d=$1; cat > /run/boot.img; [ "$(sum /run/boot.img)" = "$a" ] || die "upload damaged"
	n=$(wc -c < /run/boot.img); [ "$n" -le "$2" ] || die "image too large"; [ "$(head -c 8 /run/boot.img)" = 'ANDROID!' ] || die "not a boot image"; rw $d
	dd if=/run/boot.img of=/dev/$d bs=1M conv=notrunc,fsync 2>/dev/null || die "write failed"; echo 3 > /proc/sys/vm/drop_caches
	x=$(head -c "$n" /dev/$d | sha256sum); [ "${x%% *}" = "$a" ] || die "boot image differs after writing"; rm /run/boot.img; : > /run/booted; echo OK;;
activate) [ -e /run/synced ] && [ -e /run/booted ] || die "sync and linuxboot must succeed first in this session"
	mkdir -p /run/r; set -- $(dev linux); mount -t ext4 -o ro,noload /dev/$1 /run/r && [ -x /run/r/usr/lib/systemd/systemd ] && umount /run/r || die "no usable Linux on the linux partition"
	for p in $(pairs); do [ $p = boot ] && continue; set -- $(dev ${p}_$A) $(dev ${p}_$L); [ "$(sum /dev/$1)" = "$(sum /dev/$3)" ] || die "$p is not identical, not switching"; done
	for q in boot_a userdata; do set -- $(dev $q); blockdev --setrw /dev/$(disk $1); done; slotctl set $L --commit || die "switch failed"; echo OK;;
android) for q in boot_a userdata; do set -- $(dev $q); blockdev --setrw /dev/$(disk $1); done; slotctl set $A --commit || die "switch failed"; echo OK;;
reboot)	echo OK; (sleep 2; sync; reboot -f) >/dev/null 2>&1 &;;
*)	die "unknown step";;
esac
