#!/system/bin/sh
# (1) Mask the BadBox setuid-root backdoor /system/xbin/hotacksu (bind an empty 000 file).
if [ -u /system/xbin/hotacksu ]; then
  printf '' > /dev/.hk_block 2>/dev/null
  chmod 000 /dev/.hk_block 2>/dev/null
  mount -o bind /dev/.hk_block /system/xbin/hotacksu 2>/dev/null
fi

# (2) Firmware hard-forces com.htc.magcubicos as HOME at boot. Bring the custom launcher forward.
(
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
  sleep 1
  am start -n com.gathin.tvhome/.MainActivity
) &

# (3) Autostart PhairPlay (AirPlay/Miracast/DLNA receiver) after boot, backup to its boot receiver.
(
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
  sleep 15
  am start-foreground-service -n com.phairplay.googletv/com.phairplay.service.PhairPlayService 2>/dev/null
) &

# (4) Keep Wi-Fi out of power save (AIC8800 ps_on=Y) so casts do not self-disconnect.
#     The lock daemon is an app_process that loads the framework (~34 MB private RAM on a 1 GB
#     device), so it runs only while a sender is connected: a TCP connection in ESTABLISHED state
#     owned by the PhairPlay uid. It is released after ~30 s without one, which also rides out a
#     sender that briefly closes and reopens its data connection.
(
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
  sleep 12
  cmd wifi force-low-latency-mode enabled 2>/dev/null
  JAR=/data/adb/modules/hy300tweaks/wifilock.jar
  [ -f "$JAR" ] || exit 0
  LOCK=""; IDLE=0
  while true; do
    U=$(stat -c %u /data/data/com.phairplay.googletv 2>/dev/null)
    if [ -n "$U" ] && cat /proc/net/tcp /proc/net/tcp6 2>/dev/null | \
         awk -v u="$U" '$4 == "01" && $8 == u { f = 1 } END { exit !f }'; then
      IDLE=0
      if [ -z "$LOCK" ] || ! kill -0 "$LOCK" 2>/dev/null; then
        CLASSPATH="$JAR" app_process32 /system/bin HoldWifiLock 4 >/dev/null 2>&1 &
        LOCK=$!
      fi
    elif [ -n "$LOCK" ]; then
      IDLE=$((IDLE + 1))
      if [ "$IDLE" -ge 6 ]; then
        kill "$LOCK" 2>/dev/null
        LOCK=""; IDLE=0
      fi
    fi
    sleep 5
  done
) &

# (5) Re-neutralize BadBox / bloat on every boot. They ship in the read-only stock /product
#     (cannot be deleted) and a firmware update/reset can re-enable them. Disabling for user 0
#     persists in /data and is reversible (cmd package install-existing <pkg>).
(
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
  for p in \
    com.android.vending com.htc.storeos com.htc.htcotaupdate \
    com.android.toofifi com.toofifi.lineserver com.htc.eventuploadservice \
    com.softwinner.update android.rockchip.update.service \
    com.htc.samescreen com.mphotool.usbcastserver com.mphotool.airplay \
    com.android.music com.mobisystems.office \
    com.softwinner.TvdVideo com.softwinner.awlivetv com.hisilicon.explorer \
    com.htc.hyk_test ; do
    pm uninstall --user 0 "$p" >/dev/null 2>&1
  done
) &

# (6) The vendor launcher stays resident after the custom launcher takes over. Once the custom
#     launcher is on top, kill it (am kill only stops a process that is safe to kill). Keystone
#     runs in com.hysd.vafocus, not here, and the HOME key or the vendor settings start it again.
(
  while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 1; done
  sleep 20
  case "$(dumpsys activity activities 2>/dev/null | grep -m1 topResumedActivity)" in
    *com.gathin.tvhome*) am kill com.htc.magcubicos ;;
  esac
) &
