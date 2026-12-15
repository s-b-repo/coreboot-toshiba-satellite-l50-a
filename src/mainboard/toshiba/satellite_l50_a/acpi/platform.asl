/* SPDX-License-Identifier: GPL-2.0-only */

Method (_WAK, 1)
{
	/*
	 * Have the EC deliver its events as SCIs again and let the OS read
	 * the power source, battery and lid state anew.
	 */
	\_SB.PCI0.LPCB.EC0.EWAK ()

	Return (Package () { 0, 0 })
}

Method (_PTS, 1)
{
	/*
	 * FIXME: Nothing is sent to the EC before sleeping. The vendor
	 * firmware clears the wake reason byte at EC RAM 0x0504, adjusts two
	 * more EC RAM bytes through mailbox command 0x8e and calls into SMM.
	 * What these do is not known well enough to repeat them here.
	 */
}
