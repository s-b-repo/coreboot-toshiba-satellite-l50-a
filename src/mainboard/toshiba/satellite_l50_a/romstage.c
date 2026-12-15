/* SPDX-License-Identifier: GPL-2.0-only */

#include <northbridge/intel/haswell/haswell.h>
#include <southbridge/intel/lynxpoint/pch.h>

void mainboard_config_rcba(void)
{
	/* Same PCI interrupt routing as under the vendor firmware */
	RCBA16(D31IR) = DIR_ROUTE(PIRQA, PIRQD, PIRQC, PIRQA);
	RCBA16(D29IR) = DIR_ROUTE(PIRQH, PIRQD, PIRQA, PIRQC);
	RCBA16(D28IR) = DIR_ROUTE(PIRQA, PIRQB, PIRQC, PIRQD);
	RCBA16(D27IR) = DIR_ROUTE(PIRQG, PIRQB, PIRQC, PIRQD);
	RCBA16(D26IR) = DIR_ROUTE(PIRQA, PIRQF, PIRQC, PIRQD);
	RCBA16(D25IR) = DIR_ROUTE(PIRQE, PIRQF, PIRQG, PIRQH);
	RCBA16(D22IR) = DIR_ROUTE(PIRQA, PIRQD, PIRQC, PIRQB);
	RCBA16(D20IR) = DIR_ROUTE(PIRQA, PIRQB, PIRQC, PIRQD);
}

/*
 * The array index is the physical USB2 port (USBP0..USBP13). The xHCI numbers
 * its USB2 ports differently on this PCH:
 *
 *   physical port  0  1  2  3  4  5  6  7  8  9 10 11 12 13
 *   xHCI port      1  2  3  4  9 10 13 14  5  6  7  8 11 12
 *
 * Length and location only select the USB2 PHY tuning. They are chosen to give
 * the values the vendor firmware used where the code can produce them; no
 * trace was measured. The overcurrent pins are the ones the vendor firmware
 * programmed, which are the chipset reference defaults.
 * FIXME: check the overcurrent pins against the board.
 */
const struct usb2_port_config mainboard_usb2_ports[MAX_USB2_PORTS] = {
	/* Length, Enable, OCn#, Location */
	{ 0x0110, 1, 0, USB_PORT_BACK_PANEL },	/* external USB 2.0 connector */
	{ 0x0110, 1, 0, USB_PORT_BACK_PANEL },	/* external USB 2.0, EHCI debug port */
	{ 0x0040, 1, 1, USB_PORT_BACK_PANEL },	/* USB 3.0 connector, with USB3 port 0 */
	/* USB 3.0 connector, with USB3 port 1. DOCK selects the vendor PHY tuning. */
	{ 0x0040, 1, USB_OC_PIN_SKIP, USB_PORT_DOCK },
	/* FIXME: nothing seen on this port; the vendor firmware keeps it on EHCI */
	{ 0x0040, 1, USB_OC_PIN_SKIP, USB_PORT_INTERNAL },
	{ 0x0040, 1, 2, USB_PORT_INTERNAL },	/* webcam */
	{ 0x0040, 0, USB_OC_PIN_SKIP, USB_PORT_SKIP },	/* disabled by vendor firmware */
	{ 0x0040, 0, USB_OC_PIN_SKIP, USB_PORT_SKIP },	/* disabled by vendor firmware */
	{ 0x0040, 1, 4, USB_PORT_INTERNAL },	/* card reader */
	{ 0x0110, 1, 4, USB_PORT_MINI_PCIE },	/* Bluetooth on the WLAN card */
	{ 0x0040, 1, 5, USB_PORT_INTERNAL },	/* FIXME: nothing seen on this port */
	{ 0x0040, 1, 5, USB_PORT_INTERNAL },	/* FIXME: nothing seen on this port */
	{ 0x0110, 0, USB_OC_PIN_SKIP, USB_PORT_SKIP },	/* disabled by vendor firmware */
	{ 0x0110, 0, USB_OC_PIN_SKIP, USB_PORT_SKIP },	/* disabled by vendor firmware */
};

const struct usb3_port_config mainboard_usb3_ports[MAX_USB3_PORTS] = {
	/* Enable, OCn# */
	{ 1, 0 },	/* USB 3.0 connector, with USB2 port 2 */
	{ 1, 0 },	/* USB 3.0 connector, with USB2 port 3 */
	{ 1, 1 },	/* FIXME: nothing seen on this port, may be unused */
	{ 1, 1 },	/* FIXME: nothing seen on this port, may be unused */
	{ 0, USB_OC_PIN_SKIP },	/* this PCH has four USB3 ports */
	{ 0, USB_OC_PIN_SKIP },
};
