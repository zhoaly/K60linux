#!/usr/bin/env bash
set -euo pipefail

repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
power="$repo/out/mondrian/power/candidate"
probe="$repo/out/mondrian/display/goodix-edge"
output=${1:-$repo/out/mondrian/display/boot-b-candidate}
mkdir -p "$output"

(cd "$power" && awk '$2 == "boot-mondrian-power-candidate.img"' SHA256SUMS | shasum -a 256 -c)
(cd "$probe" && shasum -a 256 -c SHA256SUMS)

COPYFILE_DISABLE=1 tar --no-xattrs -C "$repo/mondrian/ubuntu-ram" -cf - mark-slot-healthy |
    docker run --rm -i \
        --mount "type=bind,src=$power,dst=/power,readonly" \
        --mount "type=bind,src=$probe,dst=/probe,readonly" \
        k60-linux-dev:24.04 bash -ec '
        set -o pipefail
        cd "$(mktemp -d)"
        tar -xf -
        image=boot-mondrian-display-candidate.img
        unpack_bootimg --boot_img /power/boot-mondrian-power-candidate.img --out power >&2
        unpack_bootimg --boot_img /probe/boot-mondrian-handoff.img --out probe >&2
        mkbootimg --header_version 4 --kernel probe/kernel --ramdisk power/ramdisk --output "$image"
        bytes=$(stat -c %s "$image")
        test "$bytes" -lt 201326592
        unpack_bootimg --boot_img "$image" --out candidate > verification.txt
        cmp candidate/kernel probe/kernel
        cmp candidate/ramdisk power/ramdisk
        ramdisk_bytes=$(stat -c %s candidate/ramdisk)
        cmp -n "$ramdisk_bytes" candidate/ramdisk probe/ramdisk
        tail -c "+$((ramdisk_bytes + 1))" probe/ramdisk | lz4 -dc > probe-overlay.cpio
        test "$(cpio -it --quiet < probe-overlay.cpio)" = k60-mount-root
        cpio -i --quiet --to-stdout k60-mount-root < probe-overlay.cpio > probe-mount-root
        grep -F "busybox rm -f /k60-no-return-timer" probe-mount-root >/dev/null
        grep -F "/run/systemd/system.control/k60-boot-success.service" probe-mount-root >/dev/null
        grep -F "/run/systemd/system.control/k60-boot-success.timer" probe-mount-root >/dev/null

        digest=$(sha256sum "$image" | cut -d " " -f1)
        test "$(grep -Fxc "  *) exit 1 ;;" mark-slot-healthy)" -eq 1
        awk -v size="$bytes" -v sha="$digest" '\''
        $0 == "  *) exit 1 ;;" {
            print "  *)"
            print "    digest=$(head -c " size " /dev/sde43 | sha256sum)"
            print "    [[ ${digest%% *} == " sha " ]]"
            print "    ;;"
            next
        }
        { print }
        '\'' mark-slot-healthy > k60-mark-slot-healthy
        chmod 0755 k60-mark-slot-healthy
        bash -n k60-mark-slot-healthy

        # Exercise the allowlist with ordinary files, without invoking the GPT writer.
        awk '\''/^digest=/{seen=1} /^exec \/usr\/local\/libexec\//{exit} seen'\'' \
            k60-mark-slot-healthy | sed "s#/dev/sde43#\"\$1\"#g" > verify-image-policy
        test -s verify-image-policy
        bash -euo pipefail verify-image-policy "$image"
        bash -euo pipefail verify-image-policy /power/boot-mondrian-power-candidate.img
        if bash -euo pipefail verify-image-policy /probe/boot-mondrian-handoff.img; then
            echo "Image policy accepted the transient probe" >&2
            exit 1
        fi

        printf "\nBoot image bytes: %s\nMatched the field-tested kernel and deployed power ramdisk byte for byte.\nThe transient ramdisk adds only the guarded mount script.\nImage policy accepted the candidate and power rollback, and rejected the transient probe.\n" "$bytes" >> verification.txt
        sha256sum "$image" k60-mark-slot-healthy verification.txt > SHA256SUMS
        tar -cf - "$image" k60-mark-slot-healthy verification.txt SHA256SUMS
    ' | tar -xf - -C "$output"
(cd "$output" && shasum -a 256 -c SHA256SUMS)
