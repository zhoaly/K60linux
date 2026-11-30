/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifdef __KERNEL__
#include <linux/kernel.h>
#include <linux/libfdt.h>
#include <linux/types.h>
#else
#include <libfdt.h>
#include <stdio.h>
typedef uint64_t u64;
#endif

#include "handoff.h"

static int copy_optional(void *out, int to, const void *in, int from,
			 const char *name)
{
	int length;
	const void *value = fdt_getprop(in, from, name, &length);

	if (!value)
		return length == -FDT_ERR_NOTFOUND ? 0 : length;
	return fdt_setprop(out, to, name, value, length);
}

static int memory_node(const void *fdt, int node)
{
	int length;
	const char *type = fdt_getprop(fdt, node, "device_type", &length);

	return type && length == sizeof("memory") && !memcmp(type, "memory", length);
}

static int copy_memory(void *out, const void *in)
{
	int node, to, length, err, found = 0;
	const fdt64_t *reg;

	/* The compiled board has one zero-length memory placeholder. */
	node = fdt_path_offset(out, "/memory@a0000000");
	if (node < 0)
		return node;
	err = fdt_del_node(out, node);
	if (err)
		return err;

	fdt_for_each_subnode(node, in, 0) {
		if (!memory_node(in, node))
			continue;
		reg = fdt_getprop(in, node, "reg", &length);
		if (!reg || length < 16 || length % 16)
			return -FDT_ERR_BADVALUE;
		for (int i = 0; i < length / 8; i += 2) {
			u64 start = fdt64_ld(reg + i);
			u64 size = fdt64_ld(reg + i + 1);

			if (size && start + size <= start)
				return -FDT_ERR_BADVALUE;
			found |= size != 0;
		}
		to = fdt_add_subnode(out, 0, fdt_get_name(in, node, NULL));
		if (to < 0)
			return to;
		if ((err = fdt_setprop_string(out, to, "device_type", "memory")) ||
		    (err = fdt_setprop(out, to, "reg", reg, length)) ||
		    (err = copy_optional(out, to, in, node, "linux,usable-memory")) ||
		    (err = copy_optional(out, to, in, node, "hotpluggable")))
			return err;
	}
	return found ? 0 : -FDT_ERR_BADVALUE;
}

static int preserve_region(void *out, const fdt64_t *range, int no_map)
{
	u64 start = fdt64_ld(range), size = fdt64_ld(range + 1), end = start + size;
	int root = fdt_path_offset(out, "/reserved-memory");
	int node, length, err;
	char name[48];

	if (!size || end <= start || root < 0)
		return -FDT_ERR_BADVALUE;
	fdt_for_each_subnode(node, out, root) {
		const fdt64_t *reg = fdt_getprop(out, node, "reg", &length);

		if (!reg)
			continue;
		if (length % 16)
			return -FDT_ERR_BADVALUE;
		for (int i = 0; i < length / 8; i += 2) {
			u64 a = fdt64_ld(reg + i);
			u64 b = a + fdt64_ld(reg + i + 1);

			if (a <= start && end <= b)
				return no_map && !fdt_getprop(out, node, "no-map", NULL) ?
				       -FDT_ERR_BADVALUE : 0;
			if (a < end && start < b)
				return -FDT_ERR_BADVALUE;
		}
	}
	snprintf(name, sizeof(name), "firmware-memory@%llx", (unsigned long long)start);
	node = fdt_add_subnode(out, root, name);
	if (node < 0)
		return node;
	err = fdt_setprop(out, node, "reg", range, 16);
	if (err || !no_map)
		return err;
	return fdt_setprop(out, node, "no-map", NULL, 0);
}

static int copy_reservations(void *out, const void *in)
{
	int root = fdt_path_offset(in, "/reserved-memory");
	int count = fdt_num_mem_rsv(in), node, length, err;
	uint64_t address, size;

	if (count < 0 || root < 0 || fdt_address_cells(in, root) != 2 || fdt_size_cells(in, root) != 2)
		return -FDT_ERR_BADVALUE;
	for (int i = 0; i < count; i++) {
		err = fdt_get_mem_rsv(in, i, &address, &size);
		if (err || !size || address + size <= address)
			return -FDT_ERR_BADVALUE;
		err = fdt_add_mem_rsv(out, address, size);
		if (err)
			return err;
	}
	fdt_for_each_subnode(node, in, root) {
		const fdt64_t *reg = fdt_getprop(in, node, "reg", &length);
		int no_map = fdt_getprop(in, node, "no-map", NULL) != NULL;

		if (!reg)
			continue;
		if (length % 16)
			return -FDT_ERR_BADVALUE;
		for (int i = 0; i < length / 8; i += 2) {
			err = preserve_region(out, reg + i, no_map);
			if (err)
				return err;
		}
	}
	return 0;
}

int mondrian_merge_fdt(void *out, int capacity, const void *compiled, const void *firmware)
{
	static const char * const optional[] = {
		"linux,usable-memory-range", "kaslr-seed", "rng-seed",
	};
	int from, to, start_len, end_len, err;
	const void *start, *end;
	u64 first, last;

	if (fdt_check_header(firmware) || fdt_address_cells(firmware, 0) != 2 ||
	    fdt_size_cells(firmware, 0) != 2 || fdt_node_check_compatible(firmware, 0, "qcom,cape"))
		return -FDT_ERR_BADVALUE;
	err = fdt_open_into(compiled, out, capacity);
	if (err)
		return err;
	if ((err = copy_memory(out, firmware)) || (err = copy_reservations(out, firmware)))
		return err;
	from = fdt_path_offset(firmware, "/chosen");
	if (from < 0)
		return from;
	start = fdt_getprop(firmware, from, "linux,initrd-start", &start_len);
	end = fdt_getprop(firmware, from, "linux,initrd-end", &end_len);
	if (!start || !end || (start_len != 4 && start_len != 8) || start_len != end_len)
		return -FDT_ERR_BADVALUE;
	first = start_len == 4 ? fdt32_ld(start) : fdt64_ld(start);
	last = end_len == 4 ? fdt32_ld(end) : fdt64_ld(end);
	if (last <= first || last - first > 128 * 1024 * 1024)
		return -FDT_ERR_BADVALUE;
	to = fdt_path_offset(out, "/chosen");
	if (to == -FDT_ERR_NOTFOUND)
		to = fdt_add_subnode(out, 0, "chosen");
	if (to < 0)
		return to;
	if ((err = fdt_setprop(out, to, "linux,initrd-start", start, start_len)) ||
	    (err = fdt_setprop(out, to, "linux,initrd-end", end, end_len)))
		return err;
	for (unsigned int i = 0; i < sizeof(optional) / sizeof(*optional); i++) {
		err = copy_optional(out, to, firmware, from, optional[i]);
		if (err)
			return err;
	}
	if ((err = fdt_setprop_string(out, to, "bootargs",
		"rdinit=/mondrian-init console=tty0 loglevel=7 ignore_loglevel mondrian.usb=1")) ||
	    (err = fdt_setprop_string(out, to, "mondrian,fdt-handoff", "mondrian-mainline-v1")))
		return err;
	return fdt_pack(out);
}
