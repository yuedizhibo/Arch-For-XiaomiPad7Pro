export LANG=C.UTF-8
echo "== menu"; dmesg | grep muyu-init
echo "== renderer"; u="sudo -u muyu XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus"
$u gdbus call --session -d org.kde.KWin -o /KWin -m org.kde.KWin.supportInformation 2>/dev/null | sed 's/\\n/\n/g' | grep -E "OpenGL (vendor|renderer|version)|Compositing Type|Geometry|Refresh|Scale" | head -9
echo "== cameras (frames only, nothing saved)"
for c in 1 2; do timeout 15 $u cam -c $c --capture=12 2>&1 | grep -E "fps|rror|apture" | tail -3; done
echo "== audio devices"; $u wpctl status 2>/dev/null | sed -n '/Audio/,/Video/p' | grep -vE "^ *│? *$" | head -20
echo "== keyboard service"; pgrep -af 'plasma-keyboard|fcitx5' | cut -c1-80; systemctl is-active muyu-kb-auth muyu-pen-charger
echo "== clock"; date; timedatectl show -p NTPSynchronized -p Timezone
echo "== faillock"; faillock --user muyu | tail -4
