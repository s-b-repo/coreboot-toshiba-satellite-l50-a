/* SPDX-License-Identifier: GPL-2.0-only */

/* Scope (EC0) */

Device (AC)
{
	Name (_HID, "ACPI0003")
	Name (_PCL, Package () { \_SB })

	Method (_PSR, 0, NotSerialized)
	{
		If (ECOK) {
			Return (ACPR)
		}

		/* Assume mains power as long as the EC cannot be read. */
		Return (1)
	}

	Method (_STA, 0, NotSerialized)
	{
		Return (0x0f)
	}
}
