#!/bin/sh
# Builds and installs the Adreno sensors for KDE's system monitor. Also run by pacman after updates of KDE's monitoring libraries.
set -e
s=$(cd "$(dirname "$0")" && pwd); t=$(mktemp -d); trap 'rm -rf "$t"' EXIT; cd "$t"; cp "$s"/* .
gcc -O2 -Wall -o helper helper.c
/usr/lib/qt6/moc -I. $(pkg-config --cflags-only-I Qt6Core) -I/usr/include/KF6/KCoreAddons plugin.cpp -o plugin.moc
g++ -std=c++20 -O2 -fPIC -shared -Wall -Wno-parentheses -Wno-deprecated-declarations -DQT_NO_KEYWORDS -I. $(pkg-config --cflags Qt6Core Qt6DBus Qt6Qml) -I/usr/include/qt6/QtQmlIntegration -I/usr/include/KF6/KCoreAddons -I/usr/include/KF6/KI18n -I/usr/include/ksysguard -I/usr/include/ksysguard/systemstats -I/usr/include/ksysguard/formatter \
	-o ksystemstats_plugin_gpu_msm.so plugin.cpp -Wl,--no-undefined -lKSysGuardSystemStats -lKF6CoreAddons -lKF6I18n $(pkg-config --libs Qt6Core Qt6DBus)
install -m755 helper /usr/lib/ksystemstats_msm_helper; setcap cap_sys_ptrace=ep /usr/lib/ksystemstats_msm_helper
install -m755 ksystemstats_plugin_gpu_msm.so /usr/lib/qt6/plugins/ksystemstats/
# KDE's own GPU plugin registers an empty "gpu" group that hides this one. It only serves AMD, Intel and NVIDIA: keep it out.
f=usr/lib/qt6/plugins/ksystemstats/ksystemstats_plugin_gpu.so
grep -q "^NoExtract.*$f" /etc/pacman.conf || sed -i "/^\[options\]/a NoExtract = $f" /etc/pacman.conf
rm -f "/$f"
echo "Adreno GPU sensors installed"
