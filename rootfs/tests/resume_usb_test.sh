#!/bin/bash
# usage: resume_usb_test.sh HOOK  -- runs the wake-up hook against a fake /sys in three USB states
H=$1; rc=0
one() { # name, state(host|text), expect reset yes/no
  R=$(mktemp -d); mkdir -p $R/bin $R/run $R/sys/kernel/config/usb_gadget/g1 $R/sys/class/udc $R/sys/bus/platform/drivers/{dwc3-qcom,qcom_geni_serial/888000.serial}
  D=$R/sys/bus/platform/drivers/dwc3-qcom; : > $D/unbind; : > $D/bind; echo x > $R/sys/kernel/config/usb_gadget/g1/UDC
  [ "$2" = host ] || { mkdir -p $R/sys/class/udc/a600000.usb; echo "$2" > $R/sys/class/udc/a600000.usb/state; }
  for c in systemctl bluetoothctl logger ip sleep; do printf '#!/bin/sh\nexit 0\n' > $R/bin/$c; done; printf '#!/bin/sh\necho hci0:\n' > $R/bin/btmgmt
  printf '#!/bin/bash\nwhile [ "$1" != /bin/sh ]; do shift; done; exec "$@"\n' > $R/bin/systemd-run; chmod +x $R/bin/*
  sed "s#/sys/#$R/sys/#g; s#/run/#$R/run/#g" "$H" > $R/hook; PATH=$R/bin:$PATH sh $R/hook post suspend
  [ -s $D/unbind ] && got=yes || got=no; [ $got = $3 ] && r=PASS || { r=FAIL; rc=1; }; echo "$r $1: port reset=$got, wanted $3"; rm -rf $R; }
one "USB disk plugged in (host mode)" host no
one "cable to PC stuck after sleep" "not attached" yes
one "PC link still fine" configured no
exit $rc
