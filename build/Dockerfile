# Compiler container for the ARM64 kernel and tools. build.sh builds it.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git make gcc libc6-dev gcc-aarch64-linux-gnu libc6-dev-arm64-cross \
    bc bison flex libssl-dev libelf-dev kmod cpio gzip xz-utils lz4 zstd rsync \
    device-tree-compiler python3 mkbootimg m4 alsa-utils \
    && rm -rf /var/lib/apt/lists/*
WORKDIR /work
