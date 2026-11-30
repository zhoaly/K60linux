#!/usr/bin/env bash
set -euo pipefail

fdt=/work/references/diting-ubuntu/ubuntu-diting/work/kernel-src/scripts/dtc/libfdt
sources=("$fdt"/{fdt,fdt_ro,fdt_rw,fdt_sw,fdt_wip}.c)
marker='-DPROBE_VALUE="k60-fdt-20261117"'

gcc -O2 -I "$fdt" "$marker" test.c probe.c "${sources[@]}" -o test-probe
./test-probe mondrian-stock-merged.dtb >&2

gcc -c -O2 -ffreestanding -fno-builtin -fno-stack-protector -fpie \
    -mgeneral-regs-only -fno-asynchronous-unwind-tables -ffunction-sections -fdata-sections \
    -I "$fdt" "$marker" entry.S probe.c string.c "${sources[@]}"
ld --gc-sections --no-warn-rwx-segments -T probe.ld -o probe.elf ./*.o
test -z "$(nm -u probe.elf)"
readelf -r probe.elf | grep -q 'There are no relocations'
objcopy -O binary probe.elf probe.bin
nm -n probe.elf | awk '$3=="original_entry_delta" || $3=="probe_memory_end" {print $3 "=0x" $1}' > probe-layout.txt
test "$(wc -l < probe-layout.txt)" -eq 2
sha256sum probe.bin probe-layout.txt > SHA256SUMS
tar -cf - probe.bin probe-layout.txt SHA256SUMS
