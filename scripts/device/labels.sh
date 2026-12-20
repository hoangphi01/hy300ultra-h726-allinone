#!/system/bin/sh
# Device name, auto-keystone flag, timezone, and hide the OTA rows.
# Usage (as root): sh labels.sh [conf]   where conf sets NAME='...' and TZ_ID='...'
# (a file, because a name with spaces does not survive adb shell + su -c quoting).
# /oem is a writable vfat; a .bak of each file is kept the first time.
NAME="HY300 Ultra Pro Max"
TZ_ID="Europe/Budapest"
[ -n "$1" ] && [ -f "$1" ] && . "$1"
case "$TZ_ID" in */*) ;; *) echo "bad timezone '$TZ_ID', keeping Europe/Budapest"; TZ_ID="Europe/Budapest" ;; esac

[ -f /oem/customer.prop.bak ] || cp /oem/customer.prop /oem/customer.prop.bak
sed -i -e "s/HY300Plus/$NAME/g" -e 's/^persist.sys.tpryauto=0/persist.sys.tpryauto=1/' /oem/customer.prop
grep -n -E "deviceName|modelName|tpryauto" /oem/customer.prop

# MagcubicOS About screen: hide "software update" / "online update" (they launch removed OTA apps)
[ -f /oem/shortcuts.config.bak ] || cp /oem/shortcuts.config /oem/shortcuts.config.bak
sed -i -E 's/("updateFirmware"[[:space:]]*:[[:space:]]*)true/\1false/; s/("onlineUpdate"[[:space:]]*:[[:space:]]*)true/\1false/' /oem/shortcuts.config
grep -o -E '"(updateFirmware|onlineUpdate)"[[:space:]]*:[[:space:]]*[a-z]+' /oem/shortcuts.config
sync

setprop persist.sys.timezone "$TZ_ID"
settings put global auto_time 1
settings put global auto_time_zone 0
setprop persist.sys.tpryauto 1
echo "timezone=$(getprop persist.sys.timezone)  now: $(date)"
