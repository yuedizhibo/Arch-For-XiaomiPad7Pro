#!/bin/bash
# build.sh OUT ANDROID_SLOT LINUX_SLOT TOOLS_DIR BUSYBOX [FIRMWARE_DIR]
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$1 and=$2 lin=$3 tools=$4 bb=$5 fw=${6:-}
[[ $and$lin == ab || $and$lin == ba ]] || { echo "slots must be a/b and different" >&2; exit 1; }
[ ! -e "$out" ] || { echo "$out already exists" >&2; exit 1; }
mkdir -p "$out"/{bin,sbin,proc,sys,dev,run,tmp,mnt/newroot,lib/firmware}
install -m755 "$bb" "$out/bin/busybox"
for c in sh mount umount mkdir ls cat echo grep sed sleep basename dirname tail sync reboot poweroff switch_root test dmesg; do ln -s busybox "$out/bin/$c"; done
install -m755 "$tools"/{slotctl,bootmenu,rebootarg} "$out/bin/"
sed "s/@ANDROID_SLOT@/$and/; s/@LINUX_SLOT@/$lin/" "$here/init" > "$out/init"; chmod 755 "$out/init"
if grep -q '@.*_SLOT@' "$out/init"; then echo "unsubstituted slot" >&2; exit 1; fi
if [ -n "$fw" ]; then
	# only what built-in drivers request before the real root is mounted
	for f in adsp.mdt adsp_dtb.mdt cdsp.mdt cdsp_dtb.mdt battmgr.jsn adspr.jsn adsps.jsn adspua.jsn cdspr.jsn gen71100_gmu.bin gen71100_sqe.fw gen71100_zap.mbn \
		novatek_nt36532_o81_fw_tm.bin novatek_nt36532_o81_fw_csot.bin nanosic/MCU_Upgrade.bin aw88261_acf.bin vpu30_2v.mbn Xiaomi-Pad-7-Pro-tplg.bin \
		ath12k/WCN7850/hw2.0/amss.bin ath12k/WCN7850/hw2.0/m3.bin ath12k/WCN7850/hw2.0/board-2.bin qca/hmtbtfw20.tlv qca/hmtnv20.bin; do
		[ -s "$fw/$f" ] || { echo "missing firmware $f" >&2; exit 1; }
		install -Dm644 "$fw/$f" "$out/lib/firmware/$f"
	done
	cp "$fw"/{adsp,adsp_dtb,cdsp,cdsp_dtb}.b[0-9]* "$out/lib/firmware/"; cp "$fw"/qca/hmtnv20.b* "$out/lib/firmware/qca/"
	ln -s . "$out/lib/firmware/qcom"; ln -s . "$out/lib/firmware/sm8650"
fi
du -sh "$out"
