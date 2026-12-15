/* SPDX-License-Identifier: GPL-2.0-only */

#include <device/pci_ops.h>
#include <southbridge/intel/lynxpoint/pch.h>

/* The EC exposes two windows into its RAM over LPC memory cycles. */
#define EC_MEM_WINDOW_BASE	0xff000000

/* Not in the Lynx Point header. */
#define BIOS_DEC_EN1		0xd8

/*
 * No Super I/O on this board, but the EC needs its LPC memory window before
 * the OS runs: battery data is at +0x380 and the command mailbox at +0x700.
 * Both values are the ones the vendor firmware leaves in these registers.
 */
void mainboard_config_superio(void)
{
	pci_write_config32(PCH_LPC_DEV, LGMR, EC_MEM_WINDOW_BASE | 1);

	/*
	 * Decode only the top 4 MiB as BIOS flash. The low bits of this
	 * register would also claim 0xff000000-0xff3fffff for the flash and
	 * hide the EC window.
	 */
	pci_write_config16(PCH_LPC_DEV, BIOS_DEC_EN1, 0xff00);
}
