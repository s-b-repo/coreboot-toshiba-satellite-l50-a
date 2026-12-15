/* SPDX-License-Identifier: GPL-2.0-only */

#include <device/azalia_device.h>

/* Pin configuration left by the vendor firmware (init_pin_configs of the codec) */
static const u32 idt_92hd99bxx_verbs[] = {
	AZALIA_SUBVENDOR(0, 0x1179fa49),
	AZALIA_PIN_CFG(0, 0x0a, 0x04a19040),	/* microphone jack */
	AZALIA_PIN_CFG(0, 0x0b, 0x0421401f),	/* headphone jack */
	AZALIA_PIN_CFG(0, 0x0c, 0x40f000f0),	/* not connected */
	AZALIA_PIN_CFG(0, 0x0d, 0xd9130110),	/* internal speakers */
	AZALIA_PIN_CFG(0, 0x0f, 0x40f000f0),	/* not connected */
	AZALIA_PIN_CFG(0, 0x11, 0xd9a30120),	/* internal microphone */
};

/*
 * The HDMI audio codec on the processor's own audio controller (00:03.0) is
 * set up by the Haswell northbridge code and is not listed here.
 */

const u32 pc_beep_verbs[] = {};

static struct azalia_codec mainboard_azalia_codecs[] = {
	{
		.name         = "IDT 92HD99BXX",
		.vendor_id    = 0x111d76e5,
		.subsystem_id = 0x1179fa49,
		.address      = 0,
		.verbs        = idt_92hd99bxx_verbs,
		.verb_count   = ARRAY_SIZE(idt_92hd99bxx_verbs),
	},
};

AZALIA_ARRAY_SIZES;
