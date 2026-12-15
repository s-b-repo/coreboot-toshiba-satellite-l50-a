# Toshiba Satellite L50-A (VG10S): embedded controller interface

Working notes for the coreboot port. Private: they describe the vendor ACPI
tables and the vendor EC firmware, neither of which may be published.

Sources and how they are cited:

- `dsdt.dsl:N` is line N of `analysis/acpi-decompiled/dsdt.dsl`.
- `ecfw:0xN` is file offset N in the first 0x18000 bytes of
  `hwdump/flash/bios-chip1-read1.bin` (the EC firmware image, see section 1).
  It was disassembled as 8051 code with radare2. Nothing from it is copied
  into coreboot.
- "snapshot A" is `hwdump/regs/ec-ram.txt` (taken 09:41), "snapshot B" is
  `autoport-logs/ectool.log` (09:50). Both are reads of ACPI EC space 0x00-0xff.

Confidence labels: **established** (two independent sources agree, or it is
read directly from code), **inferred** (one source, or a plausible reading),
**guess**, **unknown**.

## 0. Summary

1. The EC is an ITE 8051-family chip running Pegatron firmware (signature
   `ITE EC-V14.0`). It is not an ENE part. The exact ITE part number is not
   known. No driver in `src/ec/` matches its interface.
2. **The EC firmware is stored in the 4 MiB BIOS flash chip**, twice, at
   offsets 0x00000 and 0x18000 (0x18000 bytes each). The first UEFI firmware
   volume starts at 0x30000. A coreboot image that overwrites 0x00000-0x2ffff
   removes it. Whether the EC runs from that copy is unknown, so treat the
   region as untouchable until proven otherwise (section 1).
3. Battery, AC and thermal data can be read through the standard ACPI EC
   interface (ports 0x62/0x66): EC space 0x80-0xff holds the same bytes the
   vendor ASL reads through a memory window (section 2). Established.
4. Three things cannot be done through EC space and need the EC command
   mailbox, which is only reachable through a memory window behind the LPC
   generic memory range (LGMR = 0xff000001 under the vendor firmware):
   - telling the EC to raise SCIs for its events at all (EC RAM 0x0800 bit 7;
     nothing in the vendor ACPI does this, so the vendor BIOS or SMM does);
   - acknowledging every event (EC RAM 0x0780 must be cleared after each
     `_Qxx`, otherwise the EC holds back the next event);
   - reading the lid switch (an EC GPIO).
5. All 256 `_Qxx` methods exist in the vendor DSDT and none is empty: every
   one acknowledges the event. 61 do something besides that.
6. The snapshots were taken on battery, not on AC (section 9).

## 1. EC identity and where its firmware lives

| Fact | Evidence | Confidence |
|---|---|---|
| ACPI EC at I/O 0x62 (data) / 0x66 (command) | ECDT; `dsdt.dsl:12137-12150`; `hwdump/ioports.txt` | established |
| SCI is GPE 0x1d = PCH GPI13, inverted | ECDT; `dsdt.dsl:12163`; GPI_ROUT (LPC 0xb8) = 0x48000088; GPI_INV bit 13; GPE0_EN bit 29 | established |
| ITE 8051-family EC, Pegatron firmware | 8051 `LJMP` vector table at flash offset 0 and ITE signature block at 0x40 followed by `ITE EC-V14.0`; `$ECIF$`, `$THMC$`, `$BATC$` tags; `_HID` `ITE8708` CIR device (`dsdt.dsl:3569`) | established |
| "ENE" in the BIOS image is not the EC vendor | no ENE part string found; the ITE evidence above | inferred |
| Vendor BIOS is AMI Aptio built by Pegatron, not Insyde | ECDT/DSDT compiler ID `AMI.`; OEM ID `TOSASU`; PDB paths `...\PEGA\OBJS\PDB\AmiCpuS3Pei.pdb` | established (the project README says Insyde; that looks wrong) |
| EC firmware copy 1 at flash 0x00000-0x17fff, copy 2 at 0x18000-0x2ffff, identical | byte compare of the dump; first `_FVH` at 0x30028 | established |
| Exact ITE part number | - | unknown, read the chip marking |
| Whether the EC executes from the BIOS chip, mirrors it into internal flash at power-on, or only keeps it there for updates | - | **unknown, highest-risk open question** |

Consequence for the port: until the last row is answered, every image written
to the 4 MiB chip must carry bytes 0x00000-0x2ffff of the vendor dump
unchanged, and the coreboot flash map must not place anything there.

Other EC-related I/O the vendor firmware decodes (LPC `GEN1_DEC` = 0x240-0x25f):

| Port | Vendor name | Meaning | Confidence |
|---|---|---|---|
| 0x25a/0x25b | `ECBI`/`ECBD`, `dsdt.dsl:31480-31554` | index/data pair; indexes 0x80-0xbf hold 64 bytes used by the HDD protection device (accelerometer data) | inferred |
| 0x25c/0x25d | `AEID`/`AEIC`, `dsdt.dsl:18779-18811` | second KBC-style host channel (status bit 0 = output full, bit 1 = input full). Helpers exist, nothing calls them | inferred |
| 0x25e/0x25f | `INDX`/`DATA`, `dsdt.dsl:3532-3553` | ITE PnP configuration index/data (logical device select at 0x07, activate at 0x30). Used for the CIR device, logical device 0x0a | established |
| 0x250-0x259 | `ADBG`, `dsdt.dsl:3782-3810` | vendor debug device | not EC relevant |

`superiotool` found nothing because the configuration port is at 0x25e, not
0x2e/0x4e.

## 2. EC RAM map

### 2.1 Address spaces

- EC RAM ("xdata") is addressed with 16 bits. The vendor ASL uses addresses
  0x03xx-0x07ff, 0x0c00/0x0c01 and 0xf4a0/0xf4a2.
- **ACPI EC space offset N is EC RAM 0x0300 + N.** Established: the EC
  read/write command handlers build the address as 0x03:offset
  (`ecfw:0x5437`), and the vendor ASL reads 0x03e0-0x03e3 through its RAM
  read helper where the Field calls the same bytes `TH1R`..`TH0L`
  (`dsdt.dsl:22143-22149` against `12237-12240`).
- The EC exposes two "host RAM windows" over LPC memory cycles. The EC
  firmware sets them up itself (`ecfw:0x9240-0x9262`): window 0 at EC RAM
  0x0380, window 1 at EC RAM 0x0700, both enabled.
- Under the vendor firmware LGMR (LPC bridge 0x98) is 0xff000001 and
  BIOS_DEC_EN1 (0xd8) is 0xff00, so 0xff000000-0xff00ffff goes to LPC and the
  PCH does not treat 0xff000000-0xff0fffff as a BIOS range
  (`hwdump/lspci-nnvvvxxxx.txt`, device 00:1f.0).
- Linux reports the EC memory resource at 0xff000380-0xff00087f
  (`hwdump/iomem.txt`), which is the vendor `_CRS` with base `IEM1` and length
  0x500 (`dsdt.dsl:12151-12161`). So `IEM1` = 0xff000380 = 0xff000000 + EC RAM
  0x0380. Established.
- `IEM2` is not directly visible (both values live in CMOS, index port 0x72,
  offsets 0x5d and 0x61, `dsdt.dsl:11469-11530`). It must be 0xff000700:
  the mailbox completion code in the EC writes EC RAM 0x0701 and 0x0700
  (`ecfw:0xb8e5`), results go to 0x0740 (the vendor `EDA1` at `IEM2`+0x40),
  and the vendor ASL uses `IEM2`+0xb7/0xb8 (`dsdt.dsl:25228-25249`)
  interchangeably with RAM reads of 0x07b7/0x07b8 (`dsdt.dsl:26582-26583`).
  Inferred from three consistent observations; confirm on hardware.
- Whether the host side base 0xff000000 is the EC's default or is programmed
  by the vendor BIOS through the PnP configuration port 0x25e is unknown.

### 2.2 EC space 0x80-0xff (window 0, vendor region `ECW1`, `dsdt.dsl:12197-12252`)

"EC" is the ACPI EC space offset, i.e. the vendor Field offset + 0x80.
Values are from snapshots A / B. Width in bits.

| EC | Vendor name | W | Meaning | Snapshot A / B | Confidence |
|---|---|---|---|---|---|
| 0x81 | `EPWS` | 8 | power source: bit 0 AC present, bit 1 battery present, bit 2 second battery | 0x02 / 0x02 | established (`dsdt.dsl:19697-19730`) |
| 0x82 | `EB0S` | 8 | battery state: bit 1 charging. Bits 2 and 4 are tested together with it (`19780-19846`) but that code is broken and its result unused | 0x01 / 0x01 | bit 1 established; bit 0 "discharging" is a guess |
| 0x83 | `EB1S` | 8 | same for second battery | 0 | inferred |
| 0x84, 0x85 | `EB0R`, `EB1R` | 8 | unused by ASL | 0 | unknown |
| 0x86 | `EB0T` | 8 | battery type; 0xff means "data not valid" (`18031`, `14569`); bit 4 tested by an unused helper (`19848`) | 0x00 | 0xff rule established |
| 0x87 | `EB1T` | 8 | same, second battery | 0 | inferred |
| 0x8a | `HKEN` (bit 0, declared in the EC space Field `12187-12195`) | 1 | unused by ASL | 0 | unknown |
| 0x8c | - | 8 | not declared | 0xb0 | unknown |
| 0x90 | `B0PN` | 16 | unused by ASL; equals remaining/full in percent in both snapshots (64, 58) | 0x0040 / 0x003a | inferred: relative state of charge |
| 0x92 | `B0VL` | 16 | battery voltage, mV | 14993 / 14905 | established |
| 0x94 | `B0RC` | 16 | remaining capacity | 1727 / 1576 | established |
| 0x96 | `B0FC` | 16 | full charge capacity | 2687 / 2687 | established |
| 0x98 | `B0ST` | 16 | smart battery BatteryStatus(); 0x0300 = remaining capacity/time alarm (`14634`) | 0x00c0 (initialized, discharging) | established |
| 0x9a | `B0CC` | 16 | current in mA, signed, negative = discharge | -1768 / -808 | established |
| 0x9c | `B0TM` | 16 | unused by ASL; plausible as temperature in 0.1 K (30.1 / 31.0 degC) | 0x0bd8 / 0x0be1 | inferred |
| 0x9e | `B0C1` | 16 | unused by ASL | 0x07cb | unknown |
| 0xa0 | `B0CV` | 16 | unused by ASL; 16800 would fit a 4-cell charging voltage in mV | 0x41a0 | guess |
| 0xa2-0xa9 | - | 4x16 | not declared; four values around 3.7 V whose sum equals `B0VL` exactly in both snapshots | 0x0ea4.. | inferred: cell voltages in mV |
| 0xaa | - | 16 | not declared | 0x500c | unknown |
| 0xb0-0xc1 | `B1PN`..`B1CV` | 9x16 | second battery, same layout | 0 | inferred, no second battery here |
| 0xd0 | `B0DC` | 16 | design capacity | 3000 | established |
| 0xd2 | `B0DV` | 16 | design voltage, mV | 14800 (equals the DSDT default `14492`) | established |
| 0xd4 | `B0SN` | 16 | serial number | (not quoted) | established (`14987`) |
| 0xd6 | `B0MD` | 16 | smart battery BatteryMode(); bit 15 = capacities in 10 mWh (`14803-14836`), bit 9 used as "technology" (`14897`) | 0x0001 | established |
| 0xd8-0xdf | `B1DC`..`B1MD` | 4x16 | second battery | 0 | inferred |
| 0xe0, 0xe1 | `TH1R`, `TH1L` | 8 | thermal sensor 1 remote/local, degC | 0 / 0 | inferred from names and `22143-22149` |
| 0xe2, 0xe3 | `TH0R`, `TH0L` | 8 | thermal sensor 0 remote/local, degC | 51,50 / 59,59 | inferred |
| 0xe4 | `ECRT` | 8 | critical trip point, degC (`19274-19284`) | 98 | established |
| 0xe5 | `EPSV` | 8 | passive trip point + 1, degC (`19286-19299`) | 96 | established |
| 0xe6 | `EACT` | 8 | unused by ASL | 105 | guess: active trip |
| 0xe7 | `TERR` | 8 | unused by ASL | 0 | unknown |
| 0xe8 | `F0TS` | 16 | fan 0 speed value, units unknown (`22224`) | 900 / 894 | inferred |
| 0xea | `F1TS` | 16 | fan 1, not fitted | 0 | inferred |
| 0xec, 0xed | `F0CS`, `F1CS` | 8 | fan control state (`22223`) | 1, 1 | inferred |
| 0xee | `PCPT` | 16 | CPU temperature in degC, values >= 0x80 are discarded (`19255-19267`) | 54 / 59 | established |
| 0xfa | `SYSC` | 16 | unused by ASL | 0x0078 | unknown |

Cross checks that make the map trustworthy: remaining/full equals the
percentage byte in both snapshots; the capacity dropped by 151 mAh in the nine
minutes between the snapshots (about 1 A on average, between the two current
readings); the design
voltage equals the constant in the vendor battery package; four cell voltages
add up to the pack voltage.

### 2.3 EC space 0x00-0x7f

| EC | Meaning | Evidence | Confidence |
|---|---|---|---|
| 0x05 | `CDTD`, declared, never used | `dsdt.dsl:12192` | unknown |
| 0x0a-0x11 | ring of 8 event numbers waiting for / handed out by the query command. Five slots hold 0x88 in snapshot A, all eight in B, so three more `_Q88` events happened in between | `ecfw:0x50a5`, `ecfw:0x8ad` | established |
| 0x01, 0x02 | 0x80, 0x01 in both snapshots | - | unknown |

### 2.4 EC RAM outside EC space (reached with RAM read/write commands)

| EC RAM | Use | Evidence | Confidence |
|---|---|---|---|
| 0x04f1 | system power state, 0 = running; events are only queued when 0 | `ecfw:0x8b86` | inferred |
| 0x04fe | wake / power-on cause code; 0x31 and 0x36 make `_WAK` report a power button wake | `dsdt.dsl:31790-31801` | inferred |
| 0x0504 | wake reason flags, cleared before sleep, bit 6 tested after S3 (the test uses a logical AND, so any non-zero value matches) | `dsdt.dsl:31772-31788` | inferred |
| 0x051c | bit 1 lets `_TMP` report a value at or above critical | `dsdt.dsl:19157-19165` | inferred |
| 0x0521-0x0524 | fan override control | `dsdt.dsl:18144-18201` | inferred |
| 0x0534 | passive trip point for "passive cooling" policy | `dsdt.dsl:19297` | inferred |
| 0x0576, 0x0577 | fan related, reported to a vendor WMI tool | `dsdt.dsl:22225-22231` | unknown |
| 0x0620 | bit 7 must be set for the battery to be reported present | `dsdt.dsl:15161-15176` | established as a condition, meaning unknown |
| 0x0700-0x07ff | window 1, see mailbox below | | |
| 0x0780 | event handshake: EC writes 0xaa when it hands out an event and sends no further event until it reads 0 | `ecfw:0x14d15-0x14d4c`; every `_Qxx` ends with a write of 0 (`dsdt.dsl:19937-19940`) | established |
| 0x0781, 0x0782 | event queue fill count (max 0x2c) and read index | `ecfw:0x14d00-0x14d4c` | established |
| 0x07b0 | bit 0 set when the Toshiba HCI is enabled, bit 4 toggled by an HCI call | `dsdt.dsl:25808-25815`, `27647-27656` | inferred |
| 0x07c7 | bit 0 = touchpad disabled | `dsdt.dsl:20699-20709` | inferred |
| 0x07f8, 0x07f9 | keyboard backlight mode/timer | `dsdt.dsl:30815-30915` | inferred |
| 0x0800 | bit 7 = deliver events as SCI. Clear after EC reset | `ecfw:0x50a5`, `ecfw:0xb773`, `ecfw:0x8c84` | established |
| 0x030a-0x0311 | see 2.3 | | |

### 2.5 Command mailbox (window 1, vendor regions `ECW2`/`ECWB`/`HMW1`, `dsdt.dsl:12254-12304`)

| EC RAM | Vendor name | Meaning |
|---|---|---|
| 0x0700 | `ESEM` | semaphore. Host waits until the low nibble is 0, later writes 0x0f to start a command. The write interrupts the EC. EC writes 0xf0 when done |
| 0x0701 | `CMD1` | command; EC clears it when done |
| 0x0702-0x070d | `CDT1`..`CD12` | arguments |
| 0x0740-0x074b | `EDA1`..`ED12` | results (EC clears 0x0740-0x077f before each command) |
| 0x0740, 0x0741-0x0760 | `BCNT`, `BDAT` | SMBus block count and data |

Protocol (established: `dsdt.dsl:18045-18130` and `ecfw:0xb077-0xb0b0`,
`ecfw:0xb8e5`): wait up to 127 x 2 ms for `ESEM & 0x0f == 0`; write arguments;
write command; write 0x0f to `ESEM`; wait up to 127 x 1 ms for `CMD1 == 0`;
read results. The vendor ASL serializes this with one mutex.

Commands seen (the EC firmware table at `ecfw:0xb0b5` lists 49 command
numbers between 0x80 and 0xcc):

| Cmd | Arguments | Meaning | Evidence | Confidence |
|---|---|---|---|---|
| 0x80 | addr high, addr low | read EC RAM byte | `dsdt.dsl:18045` | established |
| 0x81 | addr high, addr low, value | write EC RAM byte | `dsdt.dsl:18088` | established |
| 0x83 / 0x84 | index (, value) | read / write fan override value | `18813`, `18851` | inferred |
| 0x85 / 0x86 | index (, value) | read / write brightness or DAC value | `18890`, `18928`, `18556` | inferred |
| 0x87 | 0 = read, 0x20 = set, 0x40 = clear; (port << 4) or pin | EC GPIO access; port 0 = A | `18203-18305`, `ecfw:0xb1e6` | established |
| 0x8e | selector, mask | modify one of several wake related bytes (0x0504, 0x0505, 0x04f6, 0x06fe, ...) | `25804-25805`, `ecfw:0xb264` | inferred, purpose unknown |
| 0x97 | 62 byte table | load fan/thermal table | `19058-19095`, `31979-32071` | inferred |
| 0x9a | SMBus protocol, address, command, data | SMBus transfer through the EC (battery at 0x0b) | `18330-18543` | established |
| 0xae | type, id | inject event (vendor WMI) | `23292` | unknown |
| 0xb0 / 0xb1 | flag | Fn lock / special key mode | `19005`, `18967` | inferred |
| 0xb2 | 0x16 / 0x17 | events as SCI on / off (EC RAM 0x0800 bit 7) | `ecfw:0xb773`; never sent by the vendor ASL | established from the firmware |
| 0xb5 | 0 / 1 | touchpad enable / disable | `20699-20709` | inferred |
| 0xb8 | 0, 3, 4, 5 | hotkey side effects (unknown) | `20314`, `20474`, `20609` | unknown |
| 0xc0 | flag | function key mode | `25813` | inferred |
| 0xc1-0xc7 | | Toshiba HCI helpers (scheduled power on and others) | `19043`, `29052-29282` | unknown |

### 2.6 Extra commands on port 0x66

Besides the five standard ACPI EC commands (0x80-0x84), the EC firmware
accepts (`ecfw:0x0a36`, handlers at `ecfw:0x0933`, `0x0943`, `0x095e`, `0x096b`):

- 0x92, then address high and address low on port 0x62: returns the EC RAM
  byte on port 0x62.
- 0x93, then address high, address low, value on port 0x62: writes EC RAM.
- 0xdc and 0xf0: flash/update related, do not use.

Established from the firmware only; not tried on hardware. ACPI code must not
use them at runtime because the OS owns ports 0x62/0x66, but coreboot C code
and `ectool`-style debugging can (for example to read 0x0780, 0x0800 or
0x0620 on the running vendor system). A second dispatcher with the same
0x80-0xcc command numbers as the mailbox exists for the port based channels
(`ecfw:0xa5ab`); its byte protocol was not traced.

## 3. How the vendor ACPI implements each function

### 3.1 AC adapter (`dsdt.dsl:14411-14434`)

`_PSR` returns `ACPF`, a byte in the vendor BIOS data area that is refreshed
from `EPWS` bit 0 in `_QA0` (`19953-19983`) and on wake (`19876-19884`).
coreboot reads EC 0x81 bit 0 directly.

### 3.2 Battery (`dsdt.dsl:14436-14757`, helpers `14798-15131`, `15159-15185`)

- Present: `B0DP` (BIOS data, "board has a battery") and EC RAM 0x0620 bit 7
  and the cached `EPWS` bit 1.
- `_BIF`: power unit from `B0MD` bit 15; design capacity `B0DC`; full
  capacity `B0FC`; design voltage `B0DV`; model via SMBus block read of
  smart battery register 0x21 through mailbox command 0x9a; OEM string is
  the constant "PEGA". When the battery reports mAh the vendor code
  multiplies everything by the rounded design voltage and reports mWh.
- `_BST`: state = charging if AC present and `EB0S` bit 1, else discharging
  (also when on AC and idle); critical if `B0ST & 0x0300`; rate = absolute
  value of `B0CC`; remaining `B0RC`; voltage `B0VL`. Some rounding near full.
- No `_BIX`, no `_BTP`.
- coreboot reads the same EC bytes, reports mAh as mAh, and reports "idle"
  instead of "discharging" when on AC without current flowing. The 0x0620
  condition and the model name are left out.

### 3.3 Lid (`dsdt.dsl:23297-23324`, `_Q81` at `20665-20685`)

`_LID` reads EC GPIO port E pin 6 with mailbox command 0x87 (1 = open; a
failed read is reported as open). `_Q81` notifies the lid device. `_PRW` is
GPE 0x10 (PCH GPI0), S4; GPE bit 16 was not enabled at runtime in the dump.
There is no lid bit in EC space that the vendor ASL uses.

### 3.4 Thermal zone and fan (`dsdt.dsl:19098-19345`)

One zone `\_TZ.THRM`: `_TMP` from `PCPT` (EC 0xee), `_CRT` from `ECRT`
(EC 0xe4), `_PSV` from `EPSV` - 1 (EC 0xe5) or EC RAM 0x0534, passive list =
all CPUs, `_TSP` 10 s. No `_ACx`, no fan device: the fan is run by the EC.
Events `_QB0`, `_QB5`, `_QB6` notify the zone. On every AC/battery change the
ASL sends a 50 byte thermal table and a 17 byte fan table with command 0x97
(`31979-32101`), chosen by Tjmax and power source. The same trip values appear in the EC
firmware's own thermal block (`$THMC$`, `ecfw:0x6e38-0x6f30`), so the EC very
likely has a default table without ACPI (inferred). `F0TS` is the only fan speed value; `TACH()` is a stub.

coreboot: no thermal zone yet (a wrong `_CRT` reading shuts the OS down, and
it is not known whether `PCPT` updates without vendor BIOS setup).

### 3.5 Backlight and hotkeys

Backlight level is not an EC function: `_BCM` goes to the Intel graphics
OpRegion (`dsdt.dsl:6582-6595`). The EC only reports the keys.

The Fn keys arrive as query events, one number for press and one for
release. Each handler pushes a Toshiba HCI event code into a FIFO of the
`VALZ` device (`PUTE`, `dsdt.dsl:30536-30564`) and, when no Toshiba driver has
enabled HCI, acts itself.

| Press / release event | HCI code | Action without Toshiba driver | Lines |
|---|---|---|---|
| `_Q0A` / `_Q2A` | 0x13b / 0x1bb (Fn-F1) | none | 20205 |
| `_Q0B` / `_Q2B` | 0x13c / 0x1bc (Fn-F2) | brightness down (Notify 0x87 on the panel) | 20230 |
| `_Q0C` / `_Q2C` | 0x13d / 0x1bd (Fn-F3) | brightness up (Notify 0x86) | 20267 |
| `_Q0D` / `_Q2D` | 0x13e / 0x1be (Fn-F4) | mailbox 0xb8 arg 5 | 20304 |
| `_Q0E` / `_Q2E` | 0x13f / 0x1bf (Fn-F5) | touchpad toggle (`_Q84`) | 20333 |
| `_Q0F`..`_Q12` / `_Q2F`..`_Q32` | 0x140-0x143 / 0x1c0-0x1c3 (Fn-F6..F9) | none | 20362-20460 |
| `_Q14` / `_Q34` | 0x157 / 0x1d7 | none / mailbox 0xb8 arg 0 | 20462 |
| `_Q15` / `_Q35` | 0x158 / 0x1d8 | wireless and Bluetooth toggle via PCH GPIO 28 and 24 (`SGPL`, 12703) | 20481 |
| `_Q6B`..`_Q6F`, `_Q70` / `_Q8B`..`_Q90` | 0x101-0x103, 0x10f, 0x139, 0x12c | mostly none; `_Q70` keyboard backlight | 20528-20773 |
| `_Q69`, `_Q6A` | - | mailbox 0xb8 arg 3 / 4 | 20605, 20629 |
| `_QD0`..`_QD7` | 0xc91, 0xc92, 0xc9f, 0x19b6, 0x19b7, 0x1ff, 0x100 | none | 20131-20203 |

Which physical key is which F-key legend was not checked on the machine.

### 3.6 All query events with a function

256 `_Qxx` methods exist (`dsdt.dsl:19947-21946`, `24912-24933`,
`32103-32117`). All of them write 0 to EC RAM 0x0780 at the end. 195 do
nothing else. The 61 others:

| Event | Function | Lines |
|---|---|---|
| `_QA0` | AC plugged/unplugged: notify AC, CPUs, battery; reload thermal table | 19953 |
| `_QA1` | battery inserted/removed: notify battery (0x80, 0x81) | 19985 |
| `_QA3` | battery state change: notify battery and AC | 20001 |
| `_QA5` | battery level event (probably low battery): notify battery | 20020 |
| `_Q81` | lid switch | 20665 |
| `_Q88` | panel/"LCD state" GPIO (port H pin 3) changed, HCI event only | 20831 |
| `_QB0`, `_QB5`, `_QB6` | thermal zone notifications | 20090-20119 |
| `_QB2` | HCI event 0x401 | 20074 |
| `_QAC`, `_QAD` | software SMI 0xc3, then CPU notifications (power limit change, guess) | 32103-32117 |
| `_QCA` | discrete GPU power sequencing | 24912 |
| `_Q82`, `_Q83` | HDD protection (accelerometer) events | 20034-20072 |
| `_Q60` | Notify `VALZ` 0x8e | 20824 |
| `_Q84` | touchpad toggle | 20687 |
| `_QFF` | mailbox 0xb8 arg 0 | 20808 |
| hotkeys | see 3.5 (43 methods) | |

Consequence: an OS-visible DSDT for this EC needs a method for every event
number the EC can send, because an event without a method is never
acknowledged and blocks all later events. The firmware side of this is
`ecfw:0x14d15`: nothing is sent while EC RAM 0x0780 is non-zero.

## 4. Dependencies on software SMIs and on the vendor BIOS

coreboot provides none of these. `ISMI(n)` writes n to port 0xb2
(`dsdt.dsl:11448-11465`).

| SMI | Caller, lines | Purpose (inferred) | Effect of losing it |
|---|---|---|---|
| 0xae / 0xaf | FADT ACPI enable/disable | SMM switches to ACPI mode; very likely where the EC is told to send SCIs (mailbox 0xb2/0x16 or equivalent), since no ASL does it | **no EC events at all** unless coreboot/ASL sends the command |
| 0x9d | `OEMS`, 15203, from `_PTS` | sleep preparation in SMM | unknown; possibly EC sleep setup |
| 0x9e | `OEMW`, 15208, from `_WAK` | wake fixups in SMM | unknown |
| sleep SMI | `SPTS` sets SLP_SMI_EN, 9398-9415 | SMM runs when the OS writes SLP_EN | unknown what SMM does there |
| 0x9a | `STBR`, 18132, on AC change (old OS) and wake | restore panel brightness | none with OpRegion backlight |
| 0x94, 0x95 | graphics display switch, 6756-6808 | legacy display switching | none |
| 0x96 | debug device, 3821 | - | none |
| 0xa3 | `ASMI`, 11460 | generic BIOS call with parameter block | only used by 0x80 debug |
| 0xa1, 0xe3, 0xe4, 0x90 | `WMI0` (ASUS-style WMI): 15331, 17426, 17855, 17895, 18000 | BIOS settings, flash access from Windows tools | vendor tools only |
| 0xb3, 0xb4 | NVIDIA GC6 / `_ON`/`_OFF`, 23647-23665, 24841, 24891 | discrete GPU power | Optimus power control needs a replacement |
| 0xc3 | `PTPT`, `_QAC`, `_QAD`, 32099-32113 | CPU power limit update after thermal table change (guess) | unknown |
| 0xd5, 0xd8 | `VALZ.SPFC`, 21 call sites 26102-30002 | read/write BIOS settings for Toshiba HCI (USB sleep charge, function key mode, boot options, ...) | those HCI calls fail |
| 0xd6 | `HAPS`, 31570-31758 | HDD protection sensor setup | HDD protection absent |
| I/O trap | `TRAP`, 9748, 9785, 10026 | DTS thermal SMI | none (coreboot has its own CPU code) |

Other vendor BIOS dependencies that are not SMIs:

- The BIOS data area `RAMW` (`dsdt.dsl:11561-11821`, address from CMOS) holds
  AC/battery flags, brightness tables, wireless device presence and many HCI
  settings. All vendor ASL that uses it has no meaning under coreboot.
- CMOS bytes at index port 0x72 (`dsdt.dsl:11469-11559`) hold `IEM1`, `IEM2`
  and option flags.
- PCH GPI15 is routed to SMI and enabled in ALT_GP_SMI_EN (0x8000), inverted.
  This is probably the EC's SMI line, used while the EC is not in SCI mode.
  Guess; with coreboot the line should simply not be routed.
- The EC's host RAM window needs LGMR and BIOS_DEC_EN1 set as in section 2.1.

## 5. Toshiba-specific devices

| Device | `_HID` | Lines | What it is | Linux |
|---|---|---|---|---|
| `\_SB.VALZ` | `TOS1900` | 25060-30627 | Toshiba HCI/SCI: `ENAB`, `SPFC` (about 4700 lines, about 30 registers), `INFO` (event FIFO). Hotkey events, touchpad, cooling method, USB charge options, panel power, keyboard backlight, battery charge mode. Hidden from pre-Vista OSes | `toshiba_acpi`. Optional. dmesg under the vendor firmware: "Supported laptop features: touchpad usb-sleep-charge usb-rapid-charge special-function-keys panel-power-on usb3 cooling-method battery-charge-mode" |
| `\_SB.BT` | `TOS6205` | 24959-25056 | Bluetooth power switch (PCH GPIO 24), rfkill style | `toshiba_bluetooth`. Optional; without it Bluetooth stays in whatever state the GPIO has |
| `\_SB.HAPS` | `TOS620A` | 31559-31761 | HDD free-fall protection, accelerometer data via ports 0x25a/0x25b, setup through SMI 0xd6 | `toshiba_haps`. Optional |
| `\WMI0` | `PNP0C14` | 11434, 15223-18028 | WMI BIOS interface for vendor Windows tools (flash, settings, all through SMIs). Its GUID table (17082) contains the Toshiba WMI event GUID 59142400-C6A3-40FA-BADB-8A2652834100, event 0x80, raised by `NTFY` (17412) | `toshiba-wmi` binds to that GUID ("Toshiba WMI hotkeys" input device in the dump) and `toshiba_acpi` then leaves hotkeys alone ("WMI event detected"). Not needed |
| `\_SB.PCI0.WMI1` | `PNP0C14`, UID `MXM2` | 23408-23630 | NVIDIA MXM / Optimus WMI interface | not EC related |

Linux needs none of them for battery, AC, lid, thermal, backlight or the
keyboard itself. Without `VALZ`/`WMI0` the Fn hotkeys that have no generic
ACPI meaning produce nothing. Rebuilding `VALZ` would mean reimplementing
`SPFC` without its SMI backend; not attempted.

## 6. What the vendor firmware does to the EC at boot, sleep and wake

| When | Action | Lines | Confidence |
|---|---|---|---|
| before the OS | switches the EC to SCI mode (EC RAM 0x0800 bit 7). Not in ASL, so BIOS or SMM | section 4 | inferred |
| EC `_INI` | acknowledges events ten times (write 0 to 0x0780) | 12306-12319 | established |
| EC `_REG` | only records that EC space is available | 12321-12327 | established |
| OS type | no "OS type" value is sent to the EC. `OSFG` only steers ASL behaviour | 11860-11920 | established |
| `VALZ.ENAB` (OS driver) | sets bit 0 of EC RAM 0x07b0, sends command 0xc0 | 25808-25815 | established |
| AC/battery change | sends thermal and fan tables (command 0x97), SMI 0xc3 | 32073-32101 | established |
| `_PTS` | command 0x8e (5, 0xff) and (3, 0xff); SMI 0xd6; write 0 to EC RAM 0x0504; SMI 0x9d; sleep SMI enabled | 25799-25806, 31606, 31772-31775, 15190-15204, 9398 | established, meaning unknown |
| `_WAK` | SMI 0x9e; reread AC/battery flags; SMI 0x9a; PCH GPIO 69 low; after S3 read EC RAM 0x0504 and 0x04fe to decide on a power button wake notification | 15206-15220, 19876-19884, 31777-31818 | established |

## 7. What the coreboot ACPI does (files in `acpi/` of the board directory)

- `ec.asl`: `EC0` (PNP0C09, GPE 29), read-only EC space fields, mailbox
  access, init in `_REG` (SCI mode on, one acknowledge, read lid), handlers
  for AC, battery, lid and the two brightness keys, and an acknowledge-only
  method for every other event number 0x01-0xff.
- `ac.asl`, `battery.asl`, `lid.asl`: children of `EC0`.
- `platform.asl`: `_WAK` repeats the EC init and notifies AC, battery, lid.
  `_PTS` does nothing.
- Writes to the EC are limited to: mailbox bytes 0x0700-0x0704, EC RAM 0x0780
  := 0 (acknowledge), command 0xb2/0x16 (SCI mode), command 0x87 in read mode.
- If the mailbox window does not answer, the code sets `MBOK` to 0 and falls
  back to a polled battery and AC adapter with the lid reported open.
- Compile check: `analysis/asl-check/wrapper.asl` wraps the files with stubs;
  `cpp -x assembler-with-cpp -E -P -I<board dir> wrapper.asl -o test.asl &&
  iasl -we test.asl` gives no errors, warnings or remarks.

Not implemented, on purpose: thermal zone, fan, `_BIX`, battery model name,
lid wake (`_PRW`), hotkeys other than brightness, touchpad/wireless toggles,
keyboard backlight, all Toshiba devices, discrete GPU power, `_PTS` EC work.

## 8. Needed outside the ACPI files

1. LPC bridge: `LGMR` (0x98) = 0xff000001 and `BIOS_DEC_EN1` (0xd8) with bit
   0 clear (vendor: 0xff00; `lenovo/s230u` uses 0xffc0 for the same purpose),
   early enough to survive into the OS and S3 resume.
2. Flash layout: keep 0x00000-0x2ffff of the 4 MiB chip as in the vendor dump.
3. GPIO13 as inverted GPI routed to SCI (already so in `gpio.c` and
   `devicetree.cb`). GPI15 should not be routed to SMI.
4. LPC I/O decode 0x60/0x64, 0x62/0x66 and 0x240-0x25f (the latter already
   in `gen1_dec`).

## 9. Observations about the collected data

- Both EC snapshots and dmesg ("AC Adapter [AC0] (off-line)", "Slot [BAT0]
  (battery present)") show the machine on battery: AC bit clear, battery
  status "discharging", current -1.8 A and -0.8 A. The note "AC plugged" for
  the snapshots is not what the data says.
- Battery at capture time: design 3000 mAh / 14.8 V, full charge 2687 mAh.

## 10. Open questions for the physical machine

1. EC chip marking, and whether the EC boots from the 4 MiB BIOS chip (is
   the chip wired to the EC as well as to the PCH?). Decides whether
   0x00000-0x2ffff is mandatory. Do not flash an image without it before
   this is known.
2. On the running vendor system, confirm the mailbox address: read
   0xff000700 (expect 0xf0 or 0x00) and 0xff000380-0xff0003ff (expect the
   same bytes as EC space 0x80-0xff). Alternatively read CMOS index 0x72
   offsets 0x5d-0x64.
3. Does the EC answer on the window with only LGMR/BIOS_DEC_EN1 set, or
   does the vendor BIOS first program the host base through port 0x25e
   (ITE PnP configuration, shared memory logical device)? Dump that logical
   device on the vendor system.
4. Is EC RAM 0x0800 bit 7 set under the vendor firmware, and when (read with
   port 0x66 command 0x92 before and after the OS enables ACPI)? Does the EC
   keep it across S3, S4, S5 and AC removal?
5. After an event without acknowledge, does the EC ever time out and
   continue? (Watch EC RAM 0x0780-0x0782.)
6. Lid: polarity of EC GPIO E6 as read by command 0x87; is the lid switch
   also wired to PCH GPIO0, and does the EC wake the machine on lid open by
   itself?
7. Fan and thermal behaviour with no ACPI and no vendor BIOS: does the fan
   follow the CPU temperature, does `PCPT` (EC 0xee) update? Needs a first
   boot with temperature monitoring and a hand on the power button.
8. Which query numbers the keys actually send (press each Fn combination
   with `acpi.debug` or EC event tracing), and which HCI codes are which key.
9. Meaning of `EB0S` bits 0, 2, 4, of EC RAM 0x0620 bit 7, of `F0TS` units,
   and of the bytes changed by command 0x8e before sleep.
10. Whether suspend/resume works with an empty `_PTS`, i.e. whether the EC
    follows the sleep signals on its own.
11. What the Haswell MRC does with `ec_present` and whether this EC
    tolerates it (devicetree currently says false).
