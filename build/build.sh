#!/bin/bash
# build.sh STEP...   Build everything for the dual boot on a Linux PC (x86-64). Nothing here touches the tablet.
#   fetch     download the pinned sources
#   firmware  take Xiaomi's and Qualcomm's firmware from YOUR ROM images (ROM=folder with modem/dsp/odm/vendor .img)
#   tools     cross-compile the small programs (boot menu, slot tool, partition tool, keyboard service, audio topology)
#   kernel    patch and compile Linux with its modules
#   images    boot-linux.img, installer.img and the HyperOS module
#   rootfs    build the Arch Linux image and cut it into pieces (needs root and about 25 GB in OUT)
# Settings (environment): W=work folder (about 8 GB, case-sensitive file system)  OUT=results  ROM=ROM images
#   ANDROID=b LINUX=a     slot HyperOS runs in, slot Linux gets. Check with "fastboot getvar current-slot". Only b/a was tested.
#   JOBS=4
set -euo pipefail
H=$(cd "$(dirname "$0")/.." && pwd); W=${W:-$H/work}; OUT=${OUT:-$H/out}; ANDROID=${ANDROID:-b}; LINUX=${LINUX:-a}; JOBS=${JOBS:-4}
[[ $ANDROID$LINUX == ab || $ANDROID$LINUX == ba ]] || { echo "ANDROID and LINUX must be a and b, and different" >&2; exit 1; }
mkdir -p "$W" "$OUT"; W=$(cd "$W" && pwd); OUT=$(cd "$OUT" && pwd); IMG=muyu-builder:local
say() { printf '\n== %s\n' "$*"; }
need() { for c in "$@"; do command -v "$c" >/dev/null || { echo "missing program: $c" >&2; exit 1; }; done; }
box() { docker run --rm --network=none -u "$(id -u):$(id -g)" -v "$W:/work" -v "$OUT:/out" -v "$H:/repo:ro" -w /work "$IMG" bash -euo pipefail -c "$1"; }
pin() { # pin DIR URL COMMIT
	[ -d "$W/src/$1/.git" ] || { git init -q "$W/src/$1"; git -C "$W/src/$1" remote add origin "$2"; }
	[ "$(git -C "$W/src/$1" rev-parse -q --verify HEAD || true)" = "$3" ] && return
	git -C "$W/src/$1" fetch -q --depth 1 origin "$3"; git -C "$W/src/$1" checkout -q "$3"; echo "$1 $3"
}
get() { # get FILE URL SHA256
	[ -s "$1" ] || { mkdir -p "$(dirname "$1")"; curl -fLsS --retry 3 -o "$1.part" "$2"; mv "$1.part" "$1"; }
	echo "$3  $1" | sha256sum -c --quiet || { echo "$1: upstream changed or the download is damaged" >&2; exit 1; }
}

fetch() {
	need git curl docker dpkg-deb patch; mkdir -p "$W/src"
	pin upstream https://github.com/yym108/xiaomi-pad-7-pro-mainline-linux de876fa8b82285a7c81564fb4d9b070f816026aa
	pin hexagonrpc https://github.com/linux-msm/hexagonrpc 3702396f3ef64a9e56af3aabc4d926f7007dd7ea
	pin vadrv https://github.com/radxa-pkg/qcom-va-driver f71edf3e38431fc23644f52c6f9db9772535cbe6
	pin devauth https://github.com/map220v/sheng_devauth 8235e2ab34894178e03e86165318b364aa57b064
	pin artopo https://github.com/linux-msm/audioreach-topology 592149f12d1606ba905f4a70dfa4d436c3aac160
	for p in hexagonrpc:hexagonrpc-0.5-muyu.patch devauth:devauth-muyu-path.patch; do d=$W/src/${p%%:*}
		[ -e "$d/.muyu-patched" ] || { patch -s -d "$d" -p1 < "$H/rootfs/patches/${p#*:}"; touch "$d/.muyu-patched"; }; done
	local f u=https://gitlab.com/kernel-firmware/linux-firmware/-/raw/main
	while read -r s f; do get "$W/linux-firmware/$f" "$u/$f" "$s"; done < "$H/build/linux-firmware.sha256"
	get "$W/busybox.deb" https://deb.debian.org/debian/pool/main/b/busybox/busybox-static_1.37.0-6+b9_arm64.deb c833be48abfa16bc19c4966ec93e289ff1ce5d2f1476cad3a57bd105378cd15c
	rm -rf "$W/busybox"; dpkg-deb -x "$W/busybox.deb" "$W/busybox"
	[ -d "$W/linux/.git" ] || git clone -q --depth 1 -b v7.4-rc3 https://github.com/torvalds/linux.git "$W/linux"
	say "building the compiler container"; docker build -q -t muyu-cross-builder:local -f "$H/build/Dockerfile" "$H/build"; docker build -q -t "$IMG" -f "$H/kernel-build/Dockerfile.rust" "$H/build"
}

firmware() {
	need 7z dump.erofs; dump.erofs --help 2>&1 | grep -q -- --cat || { echo "erofs-utils 1.8 or newer is needed" >&2; exit 1; }; local r=${ROM:?set ROM to the folder with modem.img dsp.img odm.img vendor.img} i=$W/fw-in s=$W/assets/sensors/muyu f
	for f in modem dsp odm vendor; do [ -s "$r/$f.img" ] || { echo "$r/$f.img is missing" >&2; exit 1; }; done
	cat_() { dump.erofs --cat --path="$2" "$r/$1.img" > "$3"; [ -s "$3" ] || { echo "$1.img has no $2" >&2; exit 1; }; }
	rm -rf "$i" "$W/firmware" "$W/assets/sensors"; mkdir -p "$i/mnt" "$i/vendor" "$i/odm" "$W/firmware" "$s"/{sensors/config,sensors/persist_registry,socinfo,acdb,dsp}
	(cd "$i/mnt" && 7z x -y -bso0 -bsp0 "$r/modem.img" 'image/adsp*' 'image/cdsp*' 'image/battmgr.jsn' 'image/devauth.*' 'image/fpcmuy.*' || true)
	python3 -I "$H/build/check_pil.py" "$i/mnt/image"	# 7z calls the image truncated; this compares every part with the hashes in its header
	for f in gen71100_gmu.bin gen71100_sqe.fw; do cat_ vendor /firmware/$f "$i/vendor/$f"; done
	for f in aw882xx_acf.bin gen71100_zap.mbn MCU_Upgrade.bin novatek_nt36532_o81_fw_csot.bin novatek_nt36532_o81_fw_tm.bin vpu30_2v.mbn; do cat_ odm /firmware/$f "$i/odm/$f"; done
	bash "$W/src/upstream/scripts/extract_firmware.sh" --vendor-fw-mnt "$i/mnt/image" --vendor-fw "$i/vendor" --odm-fw "$i/odm" --linux-fw "$W/linux-firmware" --out "$W/firmware" > "$W/firmware.log" 2>&1 || true
	# regdb.bin is only for other Wi-Fi regions: the regulatory data is already in board-2.bin
	if grep MISS "$W/firmware.log" | grep -v regdb.bin || ! grep -q '  OK ' "$W/firmware.log"; then tail -30 "$W/firmware.log" >&2; exit 1; fi
	install -m644 "$i/odm/novatek_nt36532_o81_fw_csot.bin" "$W/firmware/"; cp "$W"/linux-firmware/qca/hmtnv20.b* "$W/firmware/qca/"
	say "sensor configuration"
	dump.erofs --ls --path=/etc/sensors/config "$r/odm.img" | awk 'NF==3 && $2==1{print $3}' | while read -r f; do cat_ odm "/etc/sensors/config/$f" "$s/sensors/config/$f"; done
	cat_ vendor /etc/sensors/sns_reg_config "$s/sensors/sns_reg.conf"; (cd "$s/dsp" && 7z x -y -bso0 -bsp0 "$r/dsp.img" 'adsp/*')
	printf MTP > "$s/socinfo/hw_platform"; printf 642 > "$s/socinfo/soc_id"; printf 0 > "$s/socinfo/platform_subtype_id"; printf Unknown > "$s/socinfo/platform_subtype"; printf 65536 > "$s/socinfo/platform_version"; printf 1.0 > "$s/socinfo/revision"
	echo "$(find "$W/firmware" -type f | wc -l) firmware files, $(find "$s" -type f | wc -l) sensor files"
}

tools() {
	need python3 fc-match; mkdir -p "$W/arm64" "$W/assets/arm64"
	[ -s "$W/text.h" ] || python3 "$H/bootmenu/gentext.py" "${FONT:-$(fc-match -f '%{file}' 'Noto Sans CJK SC')}" "$W/text.h"
	box 'c="aarch64-linux-gnu-gcc -O2 -static -s -Wall -Wno-unused-function"; o=/work/arm64
	$c -o $o/slotctl /repo/slotctl/slotctl.c; $c -o $o/splitdata /repo/installer/splitdata.c; $c -o $o/rebootarg /repo/initramfs/rebootarg.c; $c -I/work -o $o/bootmenu /repo/bootmenu/bootmenu.c
	cd /work/src/devauth; aarch64-linux-gnu-gcc -O2 -static -s -o $o/xiaomi_devauth main.c -Llibs -lrpmbservice -lminkadaptor -lqcomtee -lqcbor -Iminkipc -Iidl -lpthread'
	cp "$W"/arm64/{slotctl,xiaomi_devauth} "$W/assets/arm64/"
	box 'm4 -I src/artopo src/upstream/rootfs/ucm2/Xiaomi-Pad-7-Pro.m4 > tplg.conf; alsatplg -c tplg.conf -o assets/Xiaomi-Pad-7-Pro-tplg.bin'
	cp "$W/assets/Xiaomi-Pad-7-Pro-tplg.bin" "$W/firmware/"; ls -la "$W/arm64"
}

kernel() {
	local l=$W/linux
	if [ "$(git -C "$l" log -1 --format=%s)" = "Linux 7.4-rc3" ]; then say "applying the patches"
		git -C "$l" -c user.name=builder -c user.email=builder@localhost am -q "$W"/src/upstream/kernel/patches/*.patch "$H"/kernel-patches/*.patch; fi
	box 'export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=local; cd /work/linux; O=/work/out; mkdir -p $O
	cp /repo/kernel-build/muyu.config $O/.config; scripts/config --file $O/.config --set-str INITRAMFS_SOURCE ""; make -s O=$O olddefconfig; make -s O=$O rustavailable
	scripts/diffconfig /repo/kernel-build/muyu.config $O/.config; nice make -s -j'"$JOBS"' O=$O qcom/sm8635-xiaomi-muyu.dtb Image modules
	rm -rf /work/mods; make -s O=$O INSTALL_MOD_PATH=/work/mods INSTALL_MOD_STRIP=1 modules_install; rm -f /work/mods/lib/modules/*/{build,source}
	tar --zstd --owner=0 --group=0 -C /work/mods -cf /work/assets/modules.tar.zst lib; cp $O/.config /out/kernel.config'
	cp "$W/assets/modules.tar.zst" "$OUT/"
}

images() {
	rm -rf "$W/ird" "$W/ird-inst"; bash "$H/initramfs/build.sh" "$W/ird" "$ANDROID" "$LINUX" "$W/arm64" "$W/busybox/usr/bin/busybox" "$W/firmware"
	bash "$H/installer/build.sh" "$W/ird-inst" "$W/ird" "$W/arm64/splitdata" "$ANDROID" "$LINUX"
	box 'export ARCH=arm64 CROSS_COMPILE=aarch64-linux-gnu- KBUILD_BUILD_USER=builder KBUILD_BUILD_HOST=local; cd /work/linux; O=/work/out; D=$O/arch/arm64/boot
	for k in linux:ird installer:ird-inst; do
		scripts/config --file $O/.config --set-str INITRAMFS_SOURCE /work/${k#*:} --set-val INITRAMFS_ROOT_UID $(id -u) --set-val INITRAMFS_ROOT_GID $(id -g) -e INITRAMFS_COMPRESSION_ZSTD -d INITRAMFS_COMPRESSION_GZIP
		make -s O=$O olddefconfig; grep -qx CONFIG_INITRAMFS_COMPRESSION_ZSTD=y $O/.config	# gzip would exceed the 64 MiB limit of the bootloader
		rm -f $O/arch/arm64/kernel/setup.o; nice make -s -j'"$JOBS"' O=$O Image; cat $D/Image $D/dts/qcom/sm8635-xiaomi-muyu.dtb > /work/${k%:*}.kernel; python3 /repo/tools/packboot.py /work/${k%:*}.kernel /work/${k%:*}.img; done'
	python3 "$H/tools/camera_rotation.py" "$W/linux.img" "$OUT/boot-linux.img"; cp "$W/installer.img" "$OUT/"
	bash "$H/android-module/build.sh" "$OUT/hyperos-bootmenu-module.zip" "$W/arm64/slotctl" "$ANDROID" "$LINUX"
	(cd "$OUT" && sha256sum boot-linux.img installer.img hyperos-bootmenu-module.zip modules.tar.zst | tee SHA256SUMS)
}

rootfs() {
	[ "$(id -u)" = 0 ] || { echo "rootfs needs root: sudo -E $0 rootfs" >&2; exit 1; }
	need unshare qemu-aarch64 mkfs.ext4 bsdtar curl; local i=$OUT/arch-rootfs.img r=$W/root b=$W/alarm.tar.gz m=https://mirrors.tuna.tsinghua.edu.cn/archlinuxarm c=$W/pkgs a=$W/assets q; q=$(command -v qemu-aarch64)
	[ -s "$b" ] || { curl -fL -o "$b.part" $m/os/ArchLinuxARM-aarch64-latest.tar.gz; echo "$(curl -fsSL $m/os/ArchLinuxARM-aarch64-latest.tar.gz.md5 | cut -c1-32)  $b.part" | md5sum -c; mv "$b.part" "$b"; }
	mkdir -p "$r" "$c" "$a/src"; ln -sfn "$W/firmware" "$a/firmware"; for d in hexagonrpc vadrv devauth; do rm -rf "$a/src/$d"; cp -r "$W/src/$d" "$a/src/"; done; rm -rf "$a/src/fprintd"; cp -r "$W/src/upstream/userspace/muyu-fprintd" "$a/src/fprintd"
	if [ ! -s "$i" ]; then truncate -s 14G "$i"; mkfs.ext4 -q -F -L MUYU_LINUX "$i"; fi
	mountpoint -q "$r" || mount -o loop,noatime "$i" "$r"; trap 'umount "$r"' EXIT
	[ -e "$r/etc/pacman.conf" ] || bsdtar -xpf "$b" -C "$r"
	bash "$H/build/ns-enter.sh" "$q" bash "$H/rootfs/stage1a.sh" "$r" "$c"
	xargs -a "$c/urls.txt" -P 6 -I{} sh -c 'for u in "{}" "{}.sig"; do f="$1/$(basename "$u")"; [ -s "$f" ] || { curl -fLsS --retry 3 -o "$f.part" "$u" && mv "$f.part" "$f"; }; done' _ "$c"
	bash "$H/build/ns-enter.sh" "$q" bash "$H/rootfs/stage2.sh" "$r" "$W/src/upstream" "$a" "$c"
	if [ "$ANDROID$LINUX" = ab ]; then sed -i 's/boot_a/boot_b/g; s/set a /set b /; s/slot a/slot b/' "$r/usr/local/sbin/muyu-slot-ok"; sed -i 's/set b /set a /; s/boot_b/boot_a/; s/slot b/slot a/' "$r/usr/local/sbin/muyu-to-hyperos"; fi
	umount "$r"; trap - EXIT; e2fsck -fn "$i" | tail -1; rm -rf "$OUT/chunks"; python3 "$H/installer/chunk.py" "$i" "$OUT/chunks"
	say "first password of user muyu: $(cat "$a/password.txt")"
}

[ $# -gt 0 ] || { sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 1; }
for s in "$@"; do case $s in fetch|firmware|tools|kernel|images|rootfs) say "$s"; "$s";; *) echo "unknown step: $s" >&2; exit 1;; esac; done
