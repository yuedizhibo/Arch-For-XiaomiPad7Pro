#!/system/bin/sh
# Runs as root (KernelSU/Magisk). Re-arms the menu slot only after a healthy HyperOS boot.
M=${0%/*}; L=$M/last.log
[ -e "$M/disable" ] && exit 0
i=0; while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; i=$((i+1)); [ $i -gt 300 ] && exit 0; done
sleep 20
[ "$(getprop ro.boot.slot_suffix)" = "_@ANDROID_SLOT@" ] || { echo "unexpected slot, nothing done" > "$L"; exit 0; }
# never interfere with a system update that is staged or merging
s=$(snapshotctl dump 2>/dev/null | sed -n 's/^Update state: //p'); case $s in ''|none) ;; *) echo "update state $s, nothing done" > "$L"; exit 0;; esac
"$M/slotctl" set @LINUX_SLOT@ --commit > "$L" 2>&1
echo "rc=$?" >> "$L"
