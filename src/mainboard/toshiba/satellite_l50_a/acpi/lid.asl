/* SPDX-License-Identifier: GPL-2.0-only */

/* Scope (EC0) */

Device (LID0)
{
	Name (_HID, EisaId ("PNP0C0D"))

	/*
	 * FIXME: No _PRW. The vendor firmware names GPE 0x10 (PCH GPI0) as
	 * wake source for the lid. Whether the lid switch really is wired to
	 * that pin, and with which polarity, has to be checked on the board.
	 */

	Method (_LID, 0, NotSerialized)
	{
		\LIDS = LIDR ()
		Return (\LIDS)
	}
}
