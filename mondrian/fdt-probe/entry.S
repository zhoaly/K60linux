/* SPDX-License-Identifier: GPL-2.0-or-later */
/* ARM64 Image entry shim. The packer fills in the original branch target. */
.section .text.entry,"ax"
.globl fdt_probe_entry
fdt_probe_entry:
	mov	x19, sp
	mov	x20, x1
	mov	x21, x2
	mov	x22, x3
	mov	x23, x30
	adr	x9, probe_stack_top
	mov	sp, x9
	bl	add_fdt_probe_marker
	dsb	sy
	mov	sp, x19
	mov	x1, x20
	mov	x2, x21
	mov	x3, x22
	mov	x30, x23
	adr	x9, fdt_probe_entry
	ldr	x10, original_entry_delta
	add	x9, x9, x10
	br	x9

.balign 8
.globl original_entry_delta
original_entry_delta:
	.quad 0

.section .bss.stack,"aw",%nobits
.balign 16
	.space 16384
probe_stack_top:
