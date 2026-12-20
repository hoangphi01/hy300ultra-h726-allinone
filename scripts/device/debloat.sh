#!/system/bin/sh
# Disable the BadBox family and bloat for user 0 (same list as the hy300tweaks
# service.sh block (5), plus a few one-time extras). Reversible with:
#   cmd package install-existing <pkg>   (or scripts/restore-projector.ps1)
# Kept on purpose: com.hysd.vafocus (keystone/autofocus), com.htc.luminaos,
# com.htc.magcubicos (vendor settings), com.softwinner.miracastReceiver.
for p in \
  com.android.vending com.htc.storeos com.htc.htcotaupdate \
  com.android.toofifi com.toofifi.lineserver com.htc.eventuploadservice \
  com.softwinner.update android.rockchip.update.service \
  com.htc.samescreen com.mphotool.usbcastserver com.mphotool.airplay \
  com.android.music com.mobisystems.office \
  com.softwinner.TvdVideo com.softwinner.awlivetv com.hisilicon.explorer \
  com.htc.hyk_test ; do
  if pm list packages | grep -qx "package:$p"; then
    echo "$p: $(pm uninstall --user 0 "$p" 2>&1)"
  else
    echo "$p: (not present)"
  fi
done
