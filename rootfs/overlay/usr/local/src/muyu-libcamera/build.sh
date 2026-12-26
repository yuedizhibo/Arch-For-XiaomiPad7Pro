#!/bin/bash
# Build libcamera 0.7.2 with gpu-stats-window.patch into a staging folder: build.sh WORKDIR. Installs nothing.
# Needs: meson python-jinja python-ply python-yaml libyuv. Pipelines stay on "auto" so that the library exports the same symbols as Arch's.
set -euo pipefail; H=$(dirname "$(readlink -f "$0")"); W=$1; mkdir -p "$W"; cd "$W"
[ -f l.tgz ] || curl -sSfL -m 120 -o l.tgz https://gitlab.freedesktop.org/camera/libcamera/-/archive/v0.7.2/libcamera-v0.7.2.tar.gz
echo "64881a4bafbda02f34861153d8f0d42be9ff46f5598408f9b585b07a10c448c9  l.tgz" | sha256sum -c
rm -rf s b stage; mkdir s; tar -xzf l.tgz -C s --strip-components=1; patch -d s -p1 < "$H/gpu-stats-window.patch"; echo 0.7.2 > s/.tarball-version
CFLAGS=-O2 CXXFLAGS=-O2 meson setup b s --prefix=/usr/local --libdir=lib/muyu-libcamera --libexecdir=lib/muyu-libcamera --buildtype=plain -Dwerror=false -Dipas=simple -Dv4l2=disabled -Dtracing=disabled -Dtest=false \
  -Dcam=disabled -Dqcam=disabled -Dlc-compliance=disabled -Dpycamera=disabled -Ddocumentation=disabled -Dgstreamer=disabled -Dsoftisp-gpu=enabled
ninja -C b; DESTDIR=$PWD/stage meson install -C b --no-rebuild; echo BUILD-OK
