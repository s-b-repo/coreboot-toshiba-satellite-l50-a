/* SPDX-License-Identifier: GPL-2.0-only */

#include <device/device.h>
#include <drivers/intel/gma/int15.h>
#include <pc80/keyboard.h>

static void mainboard_init(struct device *dev)
{
	/*
	 * autoport generated a loop here that wrote a 256-byte snapshot of the
	 * vendor EC RAM back into the EC. The EC on this board is not yet
	 * understood, and blind writes could change charging or fan behaviour,
	 * so no EC writes are done until the registers are documented.
	 */
	pc_keyboard_init(NO_AUX_DEVICE);
}

static void mainboard_enable(struct device *dev)
{
	dev->ops->init = mainboard_init;

	/*
	 * Only used when the Intel VGA option ROM is run instead of libgfxinit.
	 * The internal panel is eDP; panel type 2 is what the vendor VBT selects.
	 */
	install_intel_vga_int15_handler(GMA_INT15_ACTIVE_LFP_EDP,
					GMA_INT15_PANEL_FIT_DEFAULT,
					GMA_INT15_BOOT_DISPLAY_DEFAULT, 2);
}

struct chip_operations mainboard_ops = {
	.enable_dev = mainboard_enable,
};
