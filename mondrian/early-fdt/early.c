/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <linux/init.h>
#include <linux/libfdt.h>
#include <linux/printk.h>
#include <linux/types.h>

#include "handoff.h"

extern const unsigned char mondrian_compiled_dtb[];

/* The OF core still references the flattened data after freeing init memory. */
static unsigned char merged_fdt[256 * 1024] __aligned(8);

void *__init mondrian_early_fdt(const void *firmware)
{
	int err;

	if (!firmware)
		return NULL;
	err = mondrian_merge_fdt(merged_fdt, sizeof(merged_fdt), mondrian_compiled_dtb, firmware);
	if (err) {
		pr_crit("Mondrian FDT handoff refused: %s\n", fdt_strerror(err));
		return NULL;
	}
	pr_info("Mondrian FDT handoff enabled\n");
	return merged_fdt;
}
