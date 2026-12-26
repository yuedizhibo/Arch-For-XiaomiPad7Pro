#!/bin/bash
# build.sh OUT.zip SLOTCTL ANDROID_SLOT LINUX_SLOT
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); [[ $3$4 == ab || $3$4 == ba ]]; t=$(mktemp -d); trap 'rm -r "$t"' EXIT
for f in module.prop service.sh customize.sh; do sed "s/@ANDROID_SLOT@/$3/g; s/@LINUX_SLOT@/$4/g" "$here/$f" > "$t/$f"; done
! grep -q '@.*_SLOT@' "$t"/*; cp "$2" "$t/slotctl"; rm -f "$1"
python3 -I - "$1" "$t" <<'P'
import sys,zipfile,os
with zipfile.ZipFile(sys.argv[1],"w",zipfile.ZIP_DEFLATED) as z:
    for f in ("module.prop","customize.sh","service.sh","slotctl"):
        i=zipfile.ZipInfo(f,(2026,1,1,0,0,0)); i.external_attr=(0o100755 if f in("slotctl","service.sh") else 0o100644)<<16; i.compress_type=zipfile.ZIP_DEFLATED; z.writestr(i,open(os.path.join(sys.argv[2],f),"rb").read())
P
