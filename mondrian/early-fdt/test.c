/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <assert.h>
#include <libfdt.h>
#include <stdio.h>

#include "handoff.h"

static void load(const char *name, void *buffer, size_t capacity)
{
	FILE *file = fopen(name, "rb");
	size_t size;

	assert(file);
	size = fread(buffer, 1, capacity, file);
	assert(!ferror(file) && feof(file));
	assert(!fdt_check_header(buffer) && fdt_totalsize(buffer) == size);
	fclose(file);
}

int main(int argc, char **argv)
{
	static unsigned char original[2 * 1024 * 1024], firmware[2 * 1024 * 1024];
	static unsigned char compiled[256 * 1024], output[256 * 1024];
	fdt64_t memory[] = { cpu_to_fdt64(0xa0000000), cpu_to_fdt64(0x100000000) };
	fdt64_t region[] = { cpu_to_fdt64(0x120000000), cpu_to_fdt64(0x500000) };
	const void *value;
	const char *flag;
	uint64_t start, size;
	int node, len, err;

	assert(argc == 3);
	load(argv[1], original, sizeof(original));
	load(argv[2], compiled, sizeof(compiled));
	assert(!fdt_open_into(original, firmware, sizeof(firmware)));
	assert(!fdt_setprop(firmware, fdt_path_offset(firmware, "/memory"), "reg", memory, sizeof(memory)));
	node = fdt_path_offset(firmware, "/chosen");
	assert(!fdt_setprop_u64(firmware, node, "linux,initrd-start", 0xb3000000));
	assert(!fdt_setprop_u64(firmware, node, "linux,initrd-end", 0xb5000000));
	node = fdt_add_subnode(firmware, fdt_path_offset(firmware, "/reserved-memory"), "dynamic@120000000");
	assert(node >= 0);
	assert(!fdt_setprop(firmware, node, "reg", region, sizeof(region)));
	assert(!fdt_setprop(firmware, node, "no-map", NULL, 0));
	assert(!fdt_add_mem_rsv(firmware, 0x110000000, 0x20000));
	err = mondrian_merge_fdt(output, sizeof(output), compiled, firmware);
	if (err) {
		fprintf(stderr, "FDT fixture merge failed: %s (%d)\n", fdt_strerror(err), err);
		return 1;
	}
	assert(!fdt_node_check_compatible(output, 0, "xiaomi,mondrian"));
	node = fdt_path_offset(output, "/memory");
	value = fdt_getprop(output, node, "reg", &len);
	assert(value && len == sizeof(memory) && !memcmp(value, memory, len));
	assert(fdt_path_offset(output, "/memory@a0000000") == -FDT_ERR_NOTFOUND);
	node = fdt_path_offset(output, "/reserved-memory/firmware-memory@120000000");
	assert(node >= 0 && fdt_getprop(output, node, "no-map", NULL));
	assert(!fdt_get_mem_rsv(output, fdt_num_mem_rsv(output) - 1, &start, &size));
	assert(start == 0x110000000 && size == 0x20000);
	node = fdt_path_offset(output, "/chosen");
	assert(fdt64_ld(fdt_getprop(output, node, "linux,initrd-start", NULL)) == 0xb3000000);
	assert(fdt64_ld(fdt_getprop(output, node, "linux,initrd-end", NULL)) == 0xb5000000);
	flag = fdt_getprop(output, node, "mondrian,fdt-handoff", NULL);
	assert(flag && !strcmp(flag, "mondrian-mainline-v1"));
	assert(!fdt_delprop(firmware, fdt_path_offset(firmware, "/chosen"), "linux,initrd-end"));
	assert(mondrian_merge_fdt(output, sizeof(output), compiled, firmware) < 0);
	puts("Stock FDT fixture: RAM, /memreserve/, runtime carveout and initrd preserved; missing initrd rejected.");
}
