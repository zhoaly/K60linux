
# Retain the ABL auto-refresh path and force full copies for the installed GPU profile.
copy_mode=/sys/module/simpledrm/parameters/k60_full_copy
dt_flag=/proc/device-tree/chosen/framebuffer@b8000000/xiaomi,abl-full-copy-test
if [ -e "$dt_flag" ] && [ -w "$copy_mode" ] &&
   printf 'Y\n' > "$copy_mode" && [ "$(busybox cat "$copy_mode")" = Y ]; then
    boot_profile=/newroot/run/k60-adreno-profile
    dropins=/newroot/run/systemd/system/k60-phosh.service.d
    busybox cp -p /k60-fullcopy-start "$boot_profile/start-persistent.sh"
    cat > "$dropins/zz-fullcopy60.conf" <<'UNIT'
[Service]
Environment=K60_PHOC_PIN_PRIME=1
ExecStart=
ExecStart=/bin/sh /run/k60-adreno-profile/start-persistent.sh
UNIT
else
    printf '<3>mondrian-ubuntu: full-copy mode unavailable, retaining Pixman profile\n' > /dev/kmsg
fi
