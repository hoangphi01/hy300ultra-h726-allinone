#!/system/bin/sh
# Install the boot logo (U-Boot stage) and the boot animation (Android stage).
# Expects bootlogo.bmp (1280x720, 24-bit, exactly 2764854 bytes) and
# bootanimation.zip staged in $1. The logo currently on the device is saved to
# $1/bootlogo_before.bmp first (the stock one on the first run; pull it to keep it).
set -e
T="${1:-/data/local/tmp/logo}"
M=/data/local/tmp/bl_mnt
NEW="$T/bootlogo.bmp"

[ "$(stat -c %s "$NEW")" = "2764854" ] || { echo "bootlogo.bmp has the wrong size, aborting"; exit 1; }

# Logo 1: bootlogo.bmp in the bootloader_a FAT partition
mkdir -p $M
mount -t vfat -o rw /dev/block/by-name/bootloader_a $M
cp $M/bootlogo.bmp "$T/bootlogo_before.bmp"
cp "$NEW" $M/bootlogo.bmp
sync
cmp "$NEW" $M/bootlogo.bmp && echo "bootlogo.bmp written + verified"
umount $M
rmdir $M

# Logo 2: /oem/media wins over /system/media for the boot animation
cp "$T/bootanimation.zip" /oem/media/bootanimation.zip
sync
cmp "$T/bootanimation.zip" /oem/media/bootanimation.zip && echo "bootanimation.zip installed"
