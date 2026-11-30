/* SPDX-License-Identifier: GPL-2.0-or-later */
#include <libfdt.h>

#define FDT_LIMIT (2 * 1024 * 1024)
#define MARKER " androidboot.mondrian_fdt_probe=" PROBE_VALUE

static unsigned char edited[FDT_LIMIT] __attribute__((aligned(8)));
static char command_line[8192];

const void *add_fdt_probe_marker(const void *original)
{
	int android, chosen, length;
	const char *args;

	if (!original || fdt_check_header(original) || fdt_totalsize(original) > FDT_LIMIT)
		return original;
	if (fdt_open_into(original, edited, sizeof(edited)))
		return original;
	chosen = fdt_path_offset(edited, "/chosen");
	if (chosen < 0)
		return original;
	args = fdt_getprop(edited, chosen, "bootargs", &length);
	if (!args || length < 1 || args[length - 1] ||
	    (unsigned int)length + sizeof(MARKER) > sizeof(command_line))
		return original;
	memcpy(command_line, args, (size_t)length - 1);
	memcpy(command_line + length - 1, MARKER, sizeof(MARKER));
	if (fdt_setprop_string(edited, chosen, "bootargs", command_line))
		return original;
	android = fdt_path_offset(edited, "/firmware/android");
	if (android < 0 || fdt_setprop_string(edited, android, "mondrian_fdt_probe", PROBE_VALUE) ||
	    fdt_pack(edited))
		return original;
	return edited;
}
