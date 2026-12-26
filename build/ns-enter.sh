#!/bin/bash
# enter.sh QEMU CMD... : private user+mount namespace with its own binfmt_misc, identity uid map; global state untouched
set -euo pipefail
q=$1; shift
exec unshare --user --mount --pid --fork --map-users 0:0:65536 --map-groups 0:0:65536 --setuid 0 --setgid 0 bash -c '
set -e; mount -t binfmt_misc none /proc/sys/fs/binfmt_misc
printf "%s" ":qa64:M::\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\xb7\x00:\xff\xff\xff\xff\xff\xff\xff\x00\xff\xff\xff\xff\xff\xff\xff\xff\xfe\xff\xff\xff:$0:FPC" > /proc/sys/fs/binfmt_misc/register
exec "$@"' "$q" "$@"
