#!/system/bin/sh
# Post-reboot check. Run with `su -M -c` so /data/adb is visible.
echo "slot=$(getprop ro.boot.slot_suffix)  tz=$(getprop persist.sys.timezone)  model=$(getprop persist.sys.modelName)  tpryauto=$(getprop persist.sys.tpryauto)"
echo "module: $(ls /data/adb/modules/hy300tweaks 2>&1 | tr '\n' ' ')"
echo "hotacksu: $(ls -la /system/xbin/hotacksu 2>&1)"
echo "home: $(dumpsys activity activities 2>/dev/null | grep -m1 topResumedActivity)"
echo "wifi lock daemon running: $(ps -A -o ARGS | grep -c '[H]oldWifiLock')"
echo "BadBox packages:"
for p in com.android.vending com.htc.storeos com.htc.htcotaupdate com.android.toofifi com.toofifi.lineserver; do
  pm list packages | grep -qx "package:$p" && echo "  $p STILL PRESENT" || echo "  $p gone"
done
echo "apps: $(pm list packages | grep -E 'gathin|hy300|smarttube|aurora|zhanghai|phairplay' | sed 's/package://' | tr '\n' ' ')"
