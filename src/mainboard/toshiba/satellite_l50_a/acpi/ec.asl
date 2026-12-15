/* SPDX-License-Identifier: GPL-2.0-only */

/*
 * Embedded controller: an ITE 8051-family EC running Pegatron firmware.
 * Nothing in src/ec/ matches its interface, so it is described here.
 *
 * Two host interfaces are used:
 *
 * 1. The standard ACPI EC interface at I/O ports 0x62/0x66, SCI on GPI13.
 *    EC space offset N is EC RAM 0x0300 + N. Only reads are done through it.
 *
 * 2. A command mailbox in EC RAM at 0x0700. The EC exposes it through a host
 *    RAM window which sits behind the LPC generic memory range. With LGMR
 *    set to 0xff000000 the mailbox is at 0xff000700. It is needed because:
 *     - the EC only raises SCIs for its events after it is told to,
 *     - the EC holds back the next event until the host acknowledges the
 *       previous one by clearing EC RAM 0x0780,
 *     - the lid switch is an EC GPIO which has no copy in EC space.
 *
 * FIXME: The mailbox depends on coreboot programming LGMR (LPC bridge 0x98)
 * to 0xff000001 and keeping the PCH from claiming 0xff000000-0xff0fffff as a
 * BIOS range. Without that, MBOK stays 0 and this code degrades to a polled
 * battery and AC adapter without events or lid state. The mailbox address
 * has been derived from the EC firmware and the vendor resource list, but
 * has not been tried on hardware yet.
 *
 * FIXME: Not handled, the EC is left at its defaults:
 *  - thermal zone and fan: the EC is expected to run the fan from its own
 *    table, which is unverified. The vendor ACPI reads a CPU temperature
 *    (EC 0xee) and trip points (EC 0xe4, 0xe5) for its thermal zone.
 *  - Fn hotkeys other than the two brightness keys, touchpad and wireless
 *    toggles, keyboard backlight, Toshiba HCI (TOS1900/TOS6205/TOS620A).
 *  - sleep and wake hooks of the vendor firmware that run in SMM.
 */

#define EC_GPE_SCI		29		/* GPI13 */

#define EC_MBOX_BASE		0xff000700	/* EC RAM 0x0700 */

/* Mailbox commands */
#define EC_MBOX_WRITE_RAM	0x81	/* address high, address low, value */
#define EC_MBOX_GPIO		0x87	/* 0 = read, (port << 4) | pin */
#define EC_MBOX_EVENT_MODE	0xb2	/* 0x16 = events as SCI, 0x17 = off */

#define EC_EVENT_MODE_SCI	0x16

/* EC RAM 0x0780: set by the EC while it waits for the host to handle an event */
#define EC_EVENT_BUSY_HIGH	0x07
#define EC_EVENT_BUSY_LOW	0x80

/* Lid switch: EC GPIO port E, pin 6. High when the lid is open. */
#define EC_GPIO_LID		0x46

/* Events without any action still have to be acknowledged. */
#define EC_QACK(nn)	Method (_Q##nn, 0, NotSerialized) { EACK () }

Device (EC0)
{
	Name (_HID, EisaId ("PNP0C09"))
	Name (_UID, 0)
	Name (_GPE, EC_GPE_SCI)

	Name (_CRS, ResourceTemplate ()
	{
		IO (Decode16, 0x62, 0x62, 0, 1)
		IO (Decode16, 0x66, 0x66, 0, 1)
	})

	Name (ECOK, 0)	/* EC space can be accessed */
	Name (MBOK, 0)	/* Mailbox answers */

	Mutex (MBMX, 0)

	OperationRegion (ERAM, EmbeddedControl, 0x00, 0xff)
	Field (ERAM, ByteAcc, NoLock, Preserve)
	{
		Offset (0x81),	/* Power source status */
		ACPR, 1,	/* AC adapter present */
		B0PR, 1,	/* Battery present */
		Offset (0x82),	/* Battery state */
		    , 1,
		B0CH, 1,	/* Battery is charging */
		Offset (0x86),
		B0TY, 8,	/* 0xff: battery data not valid */
		Offset (0x92),
		B0VL, 16,	/* Voltage in mV */
		B0RC, 16,	/* Remaining capacity */
		B0FC, 16,	/* Full charge capacity */
		B0ST, 16,	/* Smart battery BatteryStatus() */
		B0CC, 16,	/* Current in mA, negative when discharging */
		Offset (0xd0),
		B0DC, 16,	/* Design capacity */
		B0DV, 16,	/* Design voltage in mV */
		B0SN, 16,	/* Serial number */
		B0MD, 16,	/* Smart battery BatteryMode() */
	}

	OperationRegion (EMBX, SystemMemory, EC_MBOX_BASE, 0x80)
	Field (EMBX, ByteAcc, NoLock, Preserve)
	{
		MSEM, 8,	/* Host writes 0x0f to start, EC writes 0xf0 when done */
		MCMD, 8,	/* Command, cleared by the EC when done */
		MAR1, 8,	/* Arguments */
		MAR2, 8,
		MAR3, 8,
		Offset (0x40),
		MRES, 8,	/* First result byte */
	}

	/*
	 * Run a mailbox command.
	 *
	 * Arg0: command, Arg1-Arg3: arguments (0 if not used by the command)
	 * Returns the first result byte, or Ones if the EC did not answer.
	 */
	Method (MBTX, 4, Serialized)
	{
		If (!MBOK) {
			Return (Ones)
		}

		If (Acquire (MBMX, 0xffff)) {
			Return (Ones)
		}

		/* Give a command which is still running time to finish. */
		Local0 = 127
		While ((MSEM & 0x0f) && Local0) {
			Sleep (2)
			Local0--
		}

		MAR1 = Arg1
		MAR2 = Arg2
		MAR3 = Arg3
		MCMD = Arg0
		MSEM = 0x0f

		Local0 = 127
		While (MCMD && Local0) {
			Sleep (1)
			Local0--
		}

		If (MCMD == 0) {
			Local1 = MRES
		} Else {
			Local1 = Ones
		}

		Release (MBMX)

		Return (Local1)
	}

	/* Tell the EC that the last event has been handled. */
	Method (EACK, 0, Serialized)
	{
		MBTX (EC_MBOX_WRITE_RAM, EC_EVENT_BUSY_HIGH, EC_EVENT_BUSY_LOW, 0)
	}

	/* Returns 1 if the lid is open or its state cannot be read. */
	Method (LIDR, 0, Serialized)
	{
		Local0 = MBTX (EC_MBOX_GPIO, 0, EC_GPIO_LID, 0)
		If (Local0 == 0) {
			Return (0)
		}
		Return (1)
	}

	/* Bring the EC into the state the handlers below rely on. */
	Method (EINI, 0, Serialized)
	{
		/* An unmapped window does not read back as a semaphore value. */
		Local0 = MSEM
		If ((Local0 == 0x00) || (Local0 == 0x0f) || (Local0 == 0xf0)) {
			MBOK = 1
		} Else {
			MBOK = 0
		}

		If (MBTX (EC_MBOX_EVENT_MODE, EC_EVENT_MODE_SCI, 0, 0) == Ones) {
			MBOK = 0
		}

		/* Release an event which was sent before anybody listened. */
		EACK ()

		\LIDS = LIDR ()
	}

	/* Called from \_WAK */
	Method (EWAK, 0, Serialized)
	{
		EINI ()

		Notify (AC, 0x80)
		Notify (BAT0, 0x81)
		Notify (BAT0, 0x80)
		Notify (LID0, 0x80)
		\PNOT ()
	}

	Method (_REG, 2, NotSerialized)
	{
		If (Arg0 == 3) {
			ECOK = Arg1
			If (Arg1) {
				EINI ()
			}
		}
	}

	/* Fn key: brightness down */
	Method (_Q0B, 0, NotSerialized)
	{
		\_SB.PCI0.GFX0.DECB ()
		EACK ()
	}

	/* Fn key: brightness up */
	Method (_Q0C, 0, NotSerialized)
	{
		\_SB.PCI0.GFX0.INCB ()
		EACK ()
	}

	/* Lid opened or closed */
	Method (_Q81, 0, NotSerialized)
	{
		\LIDS = LIDR ()
		Notify (LID0, 0x80)
		EACK ()
	}

	/* AC adapter plugged or unplugged */
	Method (_QA0, 0, NotSerialized)
	{
		Notify (AC, 0x80)
		Notify (BAT0, 0x80)
		\PNOT ()
		EACK ()
	}

	/* Battery inserted or removed */
	Method (_QA1, 0, NotSerialized)
	{
		Notify (BAT0, 0x81)
		Notify (BAT0, 0x80)
		EACK ()
	}

	/* Battery charge state changed */
	Method (_QA3, 0, NotSerialized)
	{
		Notify (BAT0, 0x81)
		Notify (BAT0, 0x80)
		Notify (AC, 0x80)
		EACK ()
	}

	/* Battery level event */
	Method (_QA5, 0, NotSerialized)
	{
		Notify (BAT0, 0x80)
		EACK ()
	}

	EC_QACK (01) EC_QACK (02) EC_QACK (03) EC_QACK (04) EC_QACK (05) EC_QACK (06)
	EC_QACK (07) EC_QACK (08) EC_QACK (09) EC_QACK (0A) EC_QACK (0D) EC_QACK (0E)
	EC_QACK (0F) EC_QACK (10) EC_QACK (11) EC_QACK (12) EC_QACK (13) EC_QACK (14)
	EC_QACK (15) EC_QACK (16) EC_QACK (17) EC_QACK (18) EC_QACK (19) EC_QACK (1A)
	EC_QACK (1B) EC_QACK (1C) EC_QACK (1D) EC_QACK (1E) EC_QACK (1F) EC_QACK (20)
	EC_QACK (21) EC_QACK (22) EC_QACK (23) EC_QACK (24) EC_QACK (25) EC_QACK (26)
	EC_QACK (27) EC_QACK (28) EC_QACK (29) EC_QACK (2A) EC_QACK (2B) EC_QACK (2C)
	EC_QACK (2D) EC_QACK (2E) EC_QACK (2F) EC_QACK (30) EC_QACK (31) EC_QACK (32)
	EC_QACK (33) EC_QACK (34) EC_QACK (35) EC_QACK (36) EC_QACK (37) EC_QACK (38)
	EC_QACK (39) EC_QACK (3A) EC_QACK (3B) EC_QACK (3C) EC_QACK (3D) EC_QACK (3E)
	EC_QACK (3F) EC_QACK (40) EC_QACK (41) EC_QACK (42) EC_QACK (43) EC_QACK (44)
	EC_QACK (45) EC_QACK (46) EC_QACK (47) EC_QACK (48) EC_QACK (49) EC_QACK (4A)
	EC_QACK (4B) EC_QACK (4C) EC_QACK (4D) EC_QACK (4E) EC_QACK (4F) EC_QACK (50)
	EC_QACK (51) EC_QACK (52) EC_QACK (53) EC_QACK (54) EC_QACK (55) EC_QACK (56)
	EC_QACK (57) EC_QACK (58) EC_QACK (59) EC_QACK (5A) EC_QACK (5B) EC_QACK (5C)
	EC_QACK (5D) EC_QACK (5E) EC_QACK (5F) EC_QACK (60) EC_QACK (61) EC_QACK (62)
	EC_QACK (63) EC_QACK (64) EC_QACK (65) EC_QACK (66) EC_QACK (67) EC_QACK (68)
	EC_QACK (69) EC_QACK (6A) EC_QACK (6B) EC_QACK (6C) EC_QACK (6D) EC_QACK (6E)
	EC_QACK (6F) EC_QACK (70) EC_QACK (71) EC_QACK (72) EC_QACK (73) EC_QACK (74)
	EC_QACK (75) EC_QACK (76) EC_QACK (77) EC_QACK (78) EC_QACK (79) EC_QACK (7A)
	EC_QACK (7B) EC_QACK (7C) EC_QACK (7D) EC_QACK (7E) EC_QACK (7F) EC_QACK (80)
	EC_QACK (82) EC_QACK (83) EC_QACK (84) EC_QACK (85) EC_QACK (86) EC_QACK (87)
	EC_QACK (88) EC_QACK (89) EC_QACK (8A) EC_QACK (8B) EC_QACK (8C) EC_QACK (8D)
	EC_QACK (8E) EC_QACK (8F) EC_QACK (90) EC_QACK (91) EC_QACK (92) EC_QACK (93)
	EC_QACK (94) EC_QACK (95) EC_QACK (96) EC_QACK (97) EC_QACK (98) EC_QACK (99)
	EC_QACK (9A) EC_QACK (9B) EC_QACK (9C) EC_QACK (9D) EC_QACK (9E) EC_QACK (9F)
	EC_QACK (A2) EC_QACK (A4) EC_QACK (A6) EC_QACK (A7) EC_QACK (A8) EC_QACK (A9)
	EC_QACK (AA) EC_QACK (AB) EC_QACK (AC) EC_QACK (AD) EC_QACK (AE) EC_QACK (AF)
	EC_QACK (B0) EC_QACK (B1) EC_QACK (B2) EC_QACK (B3) EC_QACK (B4) EC_QACK (B5)
	EC_QACK (B6) EC_QACK (B7) EC_QACK (B8) EC_QACK (B9) EC_QACK (BA) EC_QACK (BB)
	EC_QACK (BC) EC_QACK (BD) EC_QACK (BE) EC_QACK (BF) EC_QACK (C0) EC_QACK (C1)
	EC_QACK (C2) EC_QACK (C3) EC_QACK (C4) EC_QACK (C5) EC_QACK (C6) EC_QACK (C7)
	EC_QACK (C8) EC_QACK (C9) EC_QACK (CA) EC_QACK (CB) EC_QACK (CC) EC_QACK (CD)
	EC_QACK (CE) EC_QACK (CF) EC_QACK (D0) EC_QACK (D1) EC_QACK (D2) EC_QACK (D3)
	EC_QACK (D4) EC_QACK (D5) EC_QACK (D6) EC_QACK (D7) EC_QACK (D8) EC_QACK (D9)
	EC_QACK (DA) EC_QACK (DB) EC_QACK (DC) EC_QACK (DD) EC_QACK (DE) EC_QACK (DF)
	EC_QACK (E0) EC_QACK (E1) EC_QACK (E2) EC_QACK (E3) EC_QACK (E4) EC_QACK (E5)
	EC_QACK (E6) EC_QACK (E7) EC_QACK (E8) EC_QACK (E9) EC_QACK (EA) EC_QACK (EB)
	EC_QACK (EC) EC_QACK (ED) EC_QACK (EE) EC_QACK (EF) EC_QACK (F0) EC_QACK (F1)
	EC_QACK (F2) EC_QACK (F3) EC_QACK (F4) EC_QACK (F5) EC_QACK (F6) EC_QACK (F7)
	EC_QACK (F8) EC_QACK (F9) EC_QACK (FA) EC_QACK (FB) EC_QACK (FC) EC_QACK (FD)
	EC_QACK (FE) EC_QACK (FF)

	#include "ac.asl"
	#include "battery.asl"
	#include "lid.asl"
}
