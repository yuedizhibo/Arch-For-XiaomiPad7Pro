[ "$(getprop ro.product.device)" = muyu ] || [ "$(getprop ro.product.vendor.device)" = muyu ] || abort "This module is only for Xiaomi Pad 7 Pro (muyu)"
set_perm "$MODPATH/slotctl" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
