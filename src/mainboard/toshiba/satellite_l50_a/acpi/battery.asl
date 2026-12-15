/* SPDX-License-Identifier: GPL-2.0-only */

/* Scope (EC0) */

/*
 * The EC polls the smart battery and keeps a copy of its registers, which
 * is all this device reads.
 *
 * FIXME: The model name is not read. The vendor firmware fetches the smart
 * battery DeviceName() through the EC mailbox (SMBus block read).
 */

/* Smart battery BatteryMode(): capacities are in 10 mWh instead of mAh */
#define SBS_MODE_CAPACITY_MW		0x8000

/* Smart battery BatteryStatus(): remaining capacity or time alarm */
#define SBS_STATUS_REMAINING_ALARMS	0x0300

Device (BAT0)
{
	Name (_HID, EisaId ("PNP0C0A"))
	Name (_UID, 1)
	Name (_PCL, Package () { \_SB })

	Name (PBIF, Package ()
	{
		1,		/*  0: Power unit: mAh */
		0xffffffff,	/*  1: Design capacity */
		0xffffffff,	/*  2: Last full charge capacity */
		1,		/*  3: Battery technology: rechargeable */
		0xffffffff,	/*  4: Design voltage */
		0,		/*  5: Design capacity of warning */
		0,		/*  6: Design capacity of low */
		1,		/*  7: Capacity granularity 1 */
		1,		/*  8: Capacity granularity 2 */
		"Unknown",	/*  9: Model number */
		"",		/* 10: Serial number */
		"LION",		/* 11: Battery type */
		"Unknown"	/* 12: OEM information */
	})

	Name (PBST, Package ()
	{
		0,		/* 0: Battery state */
		0xffffffff,	/* 1: Present rate */
		0xffffffff,	/* 2: Remaining capacity */
		0xffffffff	/* 3: Present voltage */
	})

	/* Returns 1 if a battery is fitted and the EC has read it. */
	Method (BRDY, 0, NotSerialized)
	{
		If (ECOK) {
			If (B0PR && (B0TY != 0xff)) {
				Return (1)
			}
		}

		Return (0)
	}

	Method (_STA, 0, NotSerialized)
	{
		If (ECOK) {
			If (B0PR) {
				Return (0x1f)
			}
		}

		Return (0x0f)
	}

	Method (_BIF, 0, Serialized)
	{
		PBIF[1] = 0xffffffff
		PBIF[2] = 0xffffffff
		PBIF[4] = 0xffffffff
		PBIF[5] = 0
		PBIF[6] = 0
		PBIF[10] = ""

		If (!BRDY ()) {
			Return (PBIF)
		}

		Local0 = B0DC
		Local1 = B0FC
		Local2 = B0DV
		Local3 = B0MD

		If ((Local0 == 0xffff) || (Local1 == 0xffff) ||
		    (Local2 == 0xffff) || (Local3 == 0xffff)) {
			Return (PBIF)
		}

		If (Local3 & SBS_MODE_CAPACITY_MW) {
			PBIF[0] = 0
			Local0 *= 10
			Local1 *= 10
		} Else {
			PBIF[0] = 1
		}

		PBIF[1] = Local0
		PBIF[2] = Local1
		PBIF[4] = Local2

		/* Warn at 10 %, low at 5 % of the full charge capacity. */
		PBIF[5] = Local1 / 10
		PBIF[6] = Local1 / 20

		PBIF[10] = ToDecimalString (B0SN)

		Return (PBIF)
	}

	Method (_BST, 0, Serialized)
	{
		PBST[0] = 0
		PBST[1] = 0xffffffff
		PBST[2] = 0xffffffff
		PBST[3] = 0xffffffff

		If (!BRDY ()) {
			Return (PBST)
		}

		Local0 = B0ST
		Local1 = B0CC
		Local2 = B0RC
		Local3 = B0VL

		If ((Local0 == 0xffff) || (Local2 == 0xffff) || (Local3 == 0xffff)) {
			Return (PBST)
		}

		/* State */
		Local4 = 0
		If (B0CH) {
			Local4 = 0x02
		} ElseIf (!ACPR || (Local1 & 0x8000)) {
			Local4 = 0x01
			If (Local0 & SBS_STATUS_REMAINING_ALARMS) {
				Local4 |= 0x04
			}
		}

		/* The current is a signed 16 bit value. */
		If (Local1 & 0x8000) {
			Local1 = 0x10000 - Local1
		}

		If (B0MD & SBS_MODE_CAPACITY_MW) {
			Local1 = (Local1 * Local3) / 1000
			Local2 *= 10
		}

		PBST[0] = Local4
		PBST[1] = Local1
		PBST[2] = Local2
		PBST[3] = Local3

		Return (PBST)
	}
}
