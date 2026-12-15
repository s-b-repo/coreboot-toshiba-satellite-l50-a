# Toshiba Satellite L50-A (VG10S): board wiring evidence

Written 2026-12-15. Covers the non-ACPI board files in
`coreboot/src/mainboard/toshiba/satellite_l50_a/`. Nothing here has been tested on hardware:
every statement is derived from the logs taken under the vendor firmware.

Abbreviations for sources:

- `IT` = `autoport-logs/inteltool.log` (line numbers given as `IT:123`)
- `LSPCI` = `autoport-logs/lspci.log`
- `DSDT` = `analysis/acpi-decompiled/dsdt.dsl`
- `VBT` = `hwdump/video/vbt.bin`
- `BIOS` = `hwdump/flash/bios-chip1-read1.bin`

## 1. Two findings that change the flashing plan

### 1.1 The first 192 KiB of the BIOS chip are EC firmware

- `BIOS` offset 0x000000-0x017fff and 0x018000-0x02ffff hold two byte-identical copies of an
  8051 firmware image. It starts with an 8051 jump table (`02 00 70`), has the ITE flash
  signature at 0x40 (`a5 a5 a5 a5 a5 a5 a5 95 85 12 5a 5a aa 5f 55 55`) and the string
  `ITE EC-V14.0` at 0x50. Code ends at 0x15ae6; the rest of each copy is 0xff.
- It is this laptop's EC firmware: it contains the Toshiba battery pack names
  `PA5107U-1BRS` to `PA5110U-1BRS` (0x5766) and section tags such as `$BATC$`, `$THMC$`,
  `$KBDM$`, `$CIRC$`.
- The vendor BIOS proper starts at 0x030000: firmware volumes at 0x030000 (NVRAM, 0x18000),
  0x058000 (main, 0x2e0000), 0x338000 (NVRAM copy, 0x18000), 0x350000 (0xb0000). The NVRAM
  format is AMI `NVAR`, so the vendor BIOS is AMI Aptio, not Insyde.
- Not settled: whether the EC runs this code straight from the shared chip, or whether this
  is only an update copy for an EC with its own flash. The raw placement at offset 0 with
  the signature where the EC's boot ROM looks for it, and the unusual split of ME and BIOS
  onto separate chips, both point to the EC booting from this chip. If that is right,
  erasing this area leaves the laptop unable to power on until the chip is rewritten with
  an external programmer.
- Consequence used in `Kconfig`: `CBFS_SIZE` defaults to 0x3d0000, so CBFS covers
  0x230000-0x5fffff of the 6 MiB image, which is chip 1 offset 0x030000-0x3fffff, exactly
  the area the vendor BIOS used. **The image written to chip 1 must keep the vendor's first
  0x30000 bytes** (write only 0x030000-0x3fffff, or splice the vendor bytes into the file).

### 1.2 EC chip family

- ITE 8051-based EC (IT85xx family). Evidence besides the firmware above:
  - `DSDT:3532` uses index/data ports 0x25e/0x25f with ITE-style logical device registers
    (LDN at 0x07, activate at 0x30, I/O base at 0x60-0x63) and LDN 0x0a is the infrared
    device `ITE8708` (`DSDT:3571`).
  - `DSDT:18779` uses a second EC command/data pair at 0x25c/0x25d.
  - The ACPI EC is `\_SB.PCI0.LPCB.IEC` at 0x62/0x66 with GPE 0x1d (`ecdt.dsl`,
    `DSDT:12163`).
- The exact part number is not in the image. Two ways to get it: read the marking on the
  chip, or read ITE chip ID registers 0x20/0x21 through index port 0x25e / data port 0x25f
  (a read-only operation; `superiotool` does not probe that address, which is why it
  reported nothing).
- The `ENE` string mentioned in the top-level README is a false hit inside compressed data
  (`BIOS` 0x2569f5).
- The ACPI method names (`RRAM`, `WRAM`, `RPIN`, `SPIN`, `STBR`, `ECNV`) and the OEM ID
  `TOSASU` show an ASUS-style EC interface.

## 2. gpio.c

All 76 pins were recomputed from `IT:10-37` (GPIO_USE_SEL 0x9b6bb5ff / 0x02ff00fe / 0xbd,
GP_IO_SEL 0x8ebfeeff / 0x1f13fffd / 0xbcd, GP_LVL 0xf765fba8 / 0xfdabffcb / 0xb57,
GPO_BLINK 0x00040000, GPI_INV 0x0000a008, GP_RST_SEL1 0x01000000). The autoport values for
mode, direction, level, invert and reset all match. One addition: `.gpio18 = GPIO_BLINK`,
to reproduce GPO_BLINK (register default; the pin is native, so it has no effect).

Pin functions added as comments:

| GPIO | Config | Function | Evidence |
|---|---|---|---|
| 0 | input | lid wake event | LID `_PRW` names GPE 0x10 (`DSDT:23302`); lid state itself comes from the EC |
| 1 | input, SCI | audio related event | `_L11` (`DSDT:31953`) reads GPIO1 and drives GPIO69; GPI_ROUT bits 3:2 = 2 |
| 3 | input, inverted, SCI | optical drive attention | `_L13` (`DSDT:14378`) notifies the ZPODD device |
| 13 | input, inverted, SCI | EC SCI# | EC `_GPE` 0x1d = 16 + 13 |
| 15 | input, inverted | EC SMI# | GPI_ROUT bits 31:30 = 1 (SMI), ALT_GP_SMI_EN = 0x8000 (`IT:930`) |
| 17 | input | discrete GPU power good | polled after power enable (`DSDT:23673`) |
| 22 | output high | wireless LED | `MLED` (`DSDT:30786`) |
| 24 | output high, reset by RSMRST# | Bluetooth radio enable | `DSDT:20490`, `25028` |
| 28 | output high | WLAN radio enable | `DSDT:20504`, `31849` |
| 47 | native | PEG_A_CLKRQ# | level follows GPU power between the two dumps |
| 48 | input | unknown, read by `CHMI` | `DSDT:30921` |
| 50 | output | discrete GPU reset# | `_ON`/`_OFF` (`DSDT:24748`, `24884`) |
| 52 | input | optical drive presence | `ZODD.CKST` (`DSDT:14399`) |
| 54 | output | discrete GPU power enable | same methods as GPIO50 |
| 64 | input, reads 1 | keyboard backlight ID, 1 = not fitted | `DSDT:28961` |
| 68 | output high | optical drive power enable | ZPODD `_DSM` (`DSDT:14342`, `14357`) |
| 69 | output low | audio related, follows GPIO1 | `DSDT:31958` |
| 9, 10, 14, 40-43, 59 | native (10 is a GPIO input) | USB overcurrent pins OC5#, OC6#, OC7#, OC1#-OC4#, OC0# | standard PCH pin assignment |

Discrete GPU state: `IT` was taken with the GPU runtime-suspended (GPIO54 = 0, GPIO50 = 0,
GPIO17 = 0), `hwdump/regs/lpc-gpio-pm-rcba.txt` with it running (GPIO54 = 1, GPIO50 = 1,
GPIO17 = 1). `gpio.c` keeps the autoport levels, so coreboot leaves the GPU off and in
reset. This is the same default the T440p uses. Vendor power-up order: GPIO50 low, 100 ms,
GPIO54 high, 100 ms, GPIO50 high, 200 ms; power-down: GPIO50 low, 200 ms, GPIO54 low. The
vendor methods also touch EC pin (9,4), whose role is unknown.

## 3. USB (romstage.c)

### 3.1 Port numbering

On this PCH the xHCI numbers its USB2 ports differently from the physical ports that the
coreboot table is indexed by. The vendor's `PR2S` method (`DSDT:5792`) gives the map:

| Physical USB2 port | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 | 12 | 13 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| xHCI port (as in `lsusb`) | 1 | 2 | 3 | 4 | 9 | 10 | 13 | 14 | 5 | 6 | 7 | 8 | 11 | 12 |

Physical ports 0-7 belong to EHCI #1 (00:1d.0), 8-13 to EHCI #2 (00:1a.0).

### 3.2 What is on each port

| Port | Device | Evidence |
|---|---|---|
| 0, 1 | external USB 2.0 connectors | vendor `CNTB`/`CNTX` mark ports 0-3 connectable and visible (`DSDT:14088`, `14137`) |
| 2 | USB 3.0 connector, pairs with USB3 port 0 | `HS03` and `SSP1` share one `_PLD` (`DSDT:13569`, `13934`) |
| 3 | USB 3.0 connector, pairs with USB3 port 1 | `HS04` and `SSP2` share one `_PLD` (`DSDT:13592`, `13968`) |
| 4 | nothing seen | not connectable in ACPI; USB2PRM bit 4 clear, so the vendor keeps it on EHCI |
| 5 | webcam | `lsusb-tree.txt` xHCI port 10; `CAM0` under `HS10` (`DSDT:14198`) |
| 6, 7 | disabled by vendor | EHCI #1 port disable register 0x64 = 0xc0; xHCI USB2PDO 0x3c00 |
| 8 | card reader (Alcor 058f:6366) | `lsusb-tree.txt` xHCI port 5 |
| 9 | Bluetooth (0930:0220) on the WLAN card | `lsusb-tree.txt` EHCI #2 hub port 2; USB2PRM bit 9 clear |
| 10, 11 | nothing seen | not connectable in ACPI, not disabled by vendor |
| 12, 13 | disabled by vendor | EHCI #2 port disable register 0x64 = 0x30; xHCI USB2PDO 0x3c00 |

Registers: xHCI config space in `LSPCI` (00:14.0): USB2PR = USB2PRM = 0x3def (0xd0, 0xd4),
USB3PR = USB3PRM = 0x0f, USB2PDO = 0x3c00 (0xe4), USB3PDO = 0 (0xe8), fuses 0xa8 at 0xe0
(14 USB2 ports, 4 USB3 ports). USB2PDO is indexed by xHCI port, so bits 10-13 are physical
ports 12, 13, 6, 7. That index translation comes from Intel's reference code as I remember
it, not from a document in this project; it is confirmed here by the two EHCI port disable
registers naming the same four ports.

autoport had all four disabled ports enabled, because it ignores the EHCI disable bits of
ports that are routed to xHCI.

### 3.3 Overcurrent pins

Vendor values (`LSPCI`): EHCI #1 0x74 = 0xc0200403, EHCI #2 0x74 = 0x00300c03, xHCI
U2OCM1/2 the same, U3OCM1 = 0x00300c03. They decode to the table autoport produced, which
is identical to Intel's reference default (the T440p has the same). The mapping is
internally inconsistent for the USB 3.0 connectors (USB2 half on OC1 or none, USB3 half on
OC0), so it probably does not describe the board. Kept, with a FIXME.

### 3.4 PHY tuning (length and location)

Vendor values, bits 14:8 of the per-port register (`IT:861-874`), as (param 1, param 2):
ports 0, 1 = (7,3); 2, 4-7, 10, 11 = (5,2); 3 = (4,1); 8 = (2,1); 9, 12, 13 = (6,3).
coreboot can only produce (5,2), (6,2), (6,3), (4,1), (4,2). Choices:

- Ports 0, 1: `0x0110, BACK_PANEL` gives (6,3), the nearest to (7,3). autoport had (5,2).
- Port 3: `0x0040, DOCK` gives (4,1) exactly. It is not a dock port; the location only
  selects the tuning.
- Port 9: `0x0110, MINI_PCIE` gives (6,3) exactly.
- Port 8: `INTERNAL` gives (5,2); the vendor's weaker (2,1) cannot be expressed.
- Internal and unused ports: `INTERNAL`, (5,2), same as the vendor.

If a port misbehaves, the vendor values can be written directly with `pch_iobp_update()`.

### 3.5 USB3 ports

Ports 0 and 1 are the two connectors. Ports 2 and 3 exist in the PCH but are not
connectable according to the vendor ACPI and showed nothing; left enabled with a FIXME.
Ports 4 and 5 do not exist on this PCH (fuses) and are disabled.

### 3.6 USB debug port

`USBDEBUG_HCD_INDEX` is now 1. The EHCI debug port is physical port 1 for EHCI #1 and
port 9 for EHCI #2 (the HP 9480m and Dell E7240 ports in the tree mark index 1 as "EHCI
debug"). Port 9 is the Bluetooth module, so EHCI #2 is useless for debugging. Port 1 is an
external USB 2.0 connector: the one where a device shows up as xHCI port 2 (`usb 1-2`).

## 4. devicetree.cb

| Setting | Value | Evidence |
|---|---|---|
| `ec_present` | true (was false) | an EC exists; every in-tree laptop with an EC sets it. Only the MRC blob reads it, effect unknown (FIXME kept) |
| `usb_xhci_on_resume` | false | only the MRC blob reads it; T440p, W541 and M4800 leave it unset |
| `gfx` | `GMA_STATIC_DISPLAYS(0)` | `VBT` general features byte 1 = 0x81: SSC off |
| `gpu_ddi_e_connected` | 1 | DDI_BUF_CTL_A = 0x80000001 (`IT:5731`), 4-lane bit clear; VGA needs DDI E |
| hotplug B / C / D | 0 / 4 / 0 | PCH_PORT_HOTPLUG = 0x00001000 (`IT:7889`); SFUSE_STRAP = 2, only DDI C present (`IT:5841`) |
| `up_delay_ms` | 200 | PP_ON_DELAYS = 0x07d00001 (`IT:8988`); `VBT` T1+T3 = 2000 x 100 us |
| `down_delay_ms` | 50 | PP_OFF_DELAYS = 0x01f40001 (`IT:8989`); `VBT` T10 = 500 |
| `cycle_delay_ms` | 500 | PP_DIVISOR = 0x00186906 (`IT:8990`); `VBT` T11+T12 = 5000 |
| `backlight_on_delay_ms` | 1 | `VBT` T8 = 10 |
| `backlight_off_delay_ms` | 200 (was 1) | `VBT` T9 = 2000. The registers show 1 for both backlight delays because the Linux i915 driver writes 1 there and does these waits itself |
| `backlight_pwm_hz` | 200 | BLC_PWM_PCH_CTL2 = 0x14991499 with 128-step granularity: 135 MHz / 128 / 5273 = 200 Hz (`IT:10031`, `IT:5837`); `VBT` backlight block: 200 Hz, active high |
| `docking_supported` | 0 (was 1) | vendor FADT sets the flag, but no `_DCK` or `PNP0C15` device exists in any vendor table |
| `gen1_dec` | 0x240, 0x20 | EC ports 0x25c-0x25f and vendor debug ports 0x240-0x259 (`DSDT:3789`) |
| `gen2_dec` | 0x300, 0x8 | infrared device resources (`DSDT:3621`); probably unused |
| `gpe0_en_1` | 0x200a0046 | GPE0_EN (`IT:926`). This is the state Linux left, not a firmware setting |
| `gpi1_routing`, `gpi3_routing` | 2 (new) | GPI_ROUT = 0x48000088 (`LSPCI` 00:1f.0 offset 0xb8) |
| `gpi13_routing` | 2 | same register; EC SCI |
| GPI15 SMI routing | not set | vendor routes it to SMI; coreboot has no handler |
| `sata_port_map` | 0x31 (was 0x21) | see 4.1 |
| `sata_port0/1_gen3_dtle`, `gen3_dec`, `gen4_dec`, `gpe0_en_2` | removed | they were zero, which is the default |

PCI devices:

- 01.0: NVIDIA GT 740M (`LSPCI`, ACPI `P0P2.VGA`). Vendor reports slot implemented, slot 1,
  75 W; coreboot's default does the same, so `peg_cfg` is left unset.
- 1c.0: link down, nothing behind it, vendor marks it hotplug capable. Purpose unknown.
  Left on: turning it off makes coreboot renumber 1c.2 and 1c.3.
- 1c.1, 1c.4-1c.7: disabled by the vendor (function disable register 0x03f20001, `IT:262`).
- 1c.2: QCA9565 WLAN (ACPI `RP03.WLAN`). 1c.3: QCA8171 LAN (ACPI `RP04.GLAN`).
- 19.0 off (BUC = 0x20, `IT:261`), 1f.6 and 1f.5 off, 16.1-16.3 off (FD2 = 0x1d).

Interrupt routing: `mainboard_config_rcba()` in `romstage.c` now programs the eight DxxIR
registers with the vendor values (`IT:225-232`). They are the same as the T440p's except
D28IR (0x3210) and D22IR (0x1230).

### 4.1 SATA

- Port 5 is the optical drive (`ZODD` `_ADR` 0x0005ffff at `DSDT:14293`; `dmesg` ata6).
- The vendor firmware switches off ports without a drive: MAP = 0x1f60, PCS = 0xa020,
  0x94 = 0x1f000183, AHCI PI = 0x20. So the logs cannot show the HDD port directly.
- The SATA PHY registers (`IT:811-858`) have the vendor's receiver tuning only on the two
  lanes inteltool labels P4 and P5 (0xea002150 = 0x093f3f3f, 0xea002350 = 0x023f3f3f, with
  matching edge values); the four lanes of ports 0-3 are identical and untuned. A vendor
  tunes the ports it uses, so the HDD bay is most likely on port 4.
- This is an inference, not proof. `sata_port_map` therefore enables ports 0, 4 and 5.
  An unused enabled port costs nothing; a disabled HDD port means no boot disk.
- coreboot can only set this tuning for ports 0 and 1. If the HDD turns out to be on
  port 4 and shows link errors at 6 Gb/s, the two register values above are the ones to
  reproduce.
- Descriptor straps, not decoded: PCHSTRP9 = 0x3050408c, PCHSTRP15 = 0x0018433e.

## 5. gma-mainboard.ads

Ports are now `eDP, HDMI2, Analog, others => Disabled`.

- eDP: `VBT` child device type 0x78c6 on port DPA with AUX channel A; DDI A enabled.
- HDMI2: `VBT` child device type 0x60d2 (HDMI, no DisplayPort) on port HDMI-C, DDC pin 4;
  only DDI C is strapped present and has hotplug enabled. libgfxinit calls DDI C `HDMI2`
  on Haswell (`3rdparty/libgfxinit/common/haswell_shared/hw-gfx-gma-port_detect.adb`).
- Analog: `VBT` integrated CRT support = 1; PCH ADPA = 0x00f40000 (`IT:16038`); Linux
  lists `card0-VGA-1`.
- All three connectors belong to the Intel GPU (`hwdump/video/connectors.txt`); nouveau
  finds no outputs on the NVIDIA GPU (`dmesg`).

`mainboard.c` now installs the int15 handler for the Intel option ROM (eDP, panel type 2
as in `VBT` block 40). It only matters if the option ROM is used instead of libgfxinit.

## 6. hda_verb.c

- IDT 92HD99BXX (111d:76e5, subsystem 1179:fa49, address 0): all six pin configurations
  match `autoport-logs/codec#0` and `pin_hwC1D0`. Only comments and a whitespace fix.
- The HDMI codec (8086:2807) sits on the processor's audio controller 00:03.0. The Haswell
  northbridge code (`src/northbridge/intel/haswell/minihd.c`) programs it, so boards do not
  list it.

## 7. Kconfig

| Change | Reason |
|---|---|
| `CBFS_SIZE` default 0x3d0000 | section 1.1. The plain BIOS-region size would be 0x400000 |
| `USBDEBUG_HCD_INDEX` 1 (was 2) | section 3.6 |
| `select INTEL_INT15` | for the handler in `mainboard.c`, as on the T440p |
| `ONBOARD_VGA_IS_PRIMARY` default y | all display outputs are on the Intel GPU |
| `select INTEL_GMA_HAVE_VBT` removed | it promises a `data.vbt` in the board directory, and the VBT is not allowed there. With the select, the build looks for the missing file. Use `INTEL_GMA_ADD_VBT` with `INTEL_GMA_VBT_FILE` pointing at a private copy |
| `VGA_BIOS_ID` 8086,0416 | unchanged, matches `LSPCI` |
| `SERIRQ_CONTINUOUS_MODE` | kept. The vendor runs quiet mode (LPC 0x64 = 0x90); continuous is the safer start |
| `NO_UART_ON_SUPERIO` | kept. No Super I/O, no UART in `ioports.log` |
| `EC_ACPI` | left as autoport set it; EC work belongs to the other agent |

Not added: TPM (none in `dmesg` or ACPI), GbE region (LAN is a PCIe device), CMOS option
table (would need new files).

## 8. Open questions and the check that settles each

| Question | Check |
|---|---|
| Does the EC boot from chip 1? | Identify the EC part (marking, or chip ID via 0x25e/0x25f) and see whether it has internal flash; trace chip 1's pins to the EC or the PCH |
| Which SATA port is the HDD bay? | Fit a drive under the vendor firmware and read `dmesg` (ata1 = port 0, ata5 = port 4) |
| Which connector is USB2 port 1 (debug)? | Plug a device into each USB 2.0 connector and look for `usb 1-2` |
| Are USB2 ports 0 and 1 both wired to connectors? | Same test: `usb 1-1` and `usb 1-2`. The vendor ACPI marks both connectable, the case was not inspected |
| Is anything on USB2 ports 4, 10, 11 or USB3 ports 2, 3? | Inspect the board for unpopulated connectors or a touchscreen/WWAN option |
| Which overcurrent pin serves which connector? | Follow the power switch fault outputs on the board |
| What is behind PCIe port 1? | Inspect the board; it may be an unpopulated option |
| WLAN card form factor (for an SMBIOS slot entry) | Look at the card |
| Flash chip package | Look at the chips. The last ID read left in the SPI controller is ef 40 16 (Winbond W25Q32), probably the 4 MiB chip (`IT` SPI section, FDATA0) |
| Is `ec_present = true` harmless with this EC? | First boot with MRC; watch for EC misbehaviour |
