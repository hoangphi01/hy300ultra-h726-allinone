#!/system/bin/sh
# Push the launcher theme (config.json + optional wallpapers/*.jpg) staged in $1
# through the launcher's ThemeProvider. Direct writes to /sdcard/Android/data are
# blocked by FUSE, even for root, so the content provider is the only way in.
T="${1:-/data/local/tmp/theme}"
U=content://com.gathin.tvhome.theme
content write --uri $U/config.json < "$T/config.json" && echo "config.json ok"
for f in "$T"/wallpapers/*.jpg; do
  [ -f "$f" ] || continue
  n=$(basename "$f")
  content write --uri "$U/wallpapers/$n" < "$f" && echo "wallpaper $n ok"
done
am force-stop com.gathin.tvhome
am start -n com.gathin.tvhome/.MainActivity >/dev/null && echo "launcher restarted"
