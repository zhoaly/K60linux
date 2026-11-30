/* SPDX-License-Identifier: GPL-2.0-or-later */
ENTRY(fdt_probe_entry)
SECTIONS {
	. = 0;
	.text : { KEEP(*(.text.entry)) *(.text .text.*) }
	.rodata : { *(.rodata .rodata.*) }
	.data : { *(.data .data.*) }
	.bss (NOLOAD) : { *(.bss.stack) *(.bss .bss.* COMMON) }
	probe_memory_end = ALIGN(16);
	/DISCARD/ : { *(.comment .note.GNU-stack .eh_frame*) }
}
