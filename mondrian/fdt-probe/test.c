/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <assert.h>
#include <libfdt.h>
#include <stdio.h>

const void *add_fdt_probe_marker(const void *original);

int main(int argc, char **argv)
{
	static unsigned char stock[2 * 1024 * 1024];
	const void *probe;
	const char *old_args, *new_args;
	const fdt32_t *old_reg, *new_reg;
	int old_size, new_size;
	FILE *file;
	size_t size;

	assert(argc == 2);
	file = fopen(argv[1], "rb");
	assert(file);
	size = fread(stock, 1, sizeof(stock), file);
	assert(!ferror(file));
	fclose(file);
	assert(size >= sizeof(struct fdt_header) && !fdt_check_header(stock));
	assert(fdt_totalsize(stock) == size);
	probe = add_fdt_probe_marker(stock);
	assert(probe != stock && !fdt_check_header(probe));
	old_args = fdt_getprop(stock, fdt_path_offset(stock, "/chosen"), "bootargs", NULL);
	new_args = fdt_getprop(probe, fdt_path_offset(probe, "/chosen"), "bootargs", NULL);
	assert(old_args && new_args && !strncmp(new_args, old_args, strlen(old_args)));
	assert(!strcmp(new_args + strlen(old_args), " androidboot.mondrian_fdt_probe=" PROBE_VALUE));
	assert(!strcmp(fdt_getprop(probe, fdt_path_offset(probe, "/firmware/android"),
				   "mondrian_fdt_probe", NULL), PROBE_VALUE));
	old_reg = fdt_getprop(stock, fdt_path_offset(stock, "/memory"), "reg", &old_size);
	new_reg = fdt_getprop(probe, fdt_path_offset(probe, "/memory"), "reg", &new_size);
	assert(old_reg && new_reg && old_size == new_size && !memcmp(old_reg, new_reg, old_size));
	assert(add_fdt_probe_marker(NULL) == NULL);
	puts("Stock DTB marker and memory preservation passed.");
}
