/* SPDX-License-Identifier: GPL-2.0-or-later */
#ifndef MONDRIAN_HANDOFF_H
#define MONDRIAN_HANDOFF_H

#ifdef __KERNEL__
#include <linux/init.h>
void *__init mondrian_early_fdt(const void *firmware);
#endif

int mondrian_merge_fdt(void *out, int capacity, const void *compiled, const void *firmware);

#endif
