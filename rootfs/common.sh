# sourced by the stages; runs inside ns/enter.sh with R set
umask 022
mount --rbind /dev "$R/dev"; mount --make-rslave "$R/dev"; mount -t proc proc "$R/proc"; mount -t tmpfs tmpfs "$R/run"; mount -t tmpfs tmpfs "$R/tmp"
rm -f "$R/etc/resolv.conf"; cat /etc/resolv.conf > "$R/etc/resolv.conf"
ch() { chroot "$R" /usr/bin/env -i PATH=/usr/bin HOME=/root LC_ALL=C.UTF-8 "$@"; }
PKGS="base-devel meson ninja cmake sudo vim git curl htop fastfetch openssh networkmanager iwd bluez bluez-utils python python-gobject python-dbus
mesa vulkan-freedreno vulkan-headers vulkan-icd-loader glslang mesa-utils xorg-xwayland pipewire pipewire-alsa pipewire-pulse wireplumber alsa-utils alsa-ucm-conf
plasma-desktop kwin sddm sddm-kcm kscreen powerdevil plasma-nm plasma-pa bluedevil breeze breeze-gtk kdialog plasma-systemmonitor xdg-desktop-portal-kde
konsole dolphin kate spectacle ark gwenview noto-fonts noto-fonts-cjk noto-fonts-emoji
fcitx5 fcitx5-chinese-addons fcitx5-configtool fcitx5-gtk fcitx5-qt firefox mpv ffmpeg libva libva-utils
iio-sensor-proxy libcamera pipewire-libcamera gst-plugins-base gst-plugin-pipewire v4l-utils fprintd protobuf-c libgudev polkit libnotify e2fsprogs dosfstools exfatprogs ntfsprogs dnsmasq wireless-regdb"
OPT="plasma-keyboard kamoso gst-plugin-libcamera libcamera-tools libcamera-ipa keyd qrtr qrtr-ns pd-mapper tqftpserv rmtfs libssc libqmi"
