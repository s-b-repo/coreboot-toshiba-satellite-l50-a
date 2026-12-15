# coreboot port for the Toshiba Satellite L50-A (board VG10S)

An **in-progress, never-booted** coreboot port for the Toshiba Satellite L50-A
laptop (Haswell, i7-4700MQ, HM86 Lynx Point). This repository holds the board
source, documentation, the reverse-engineering notes the port was built
from, and — deliberately, at the machine owner's direction — the complete
vendor/Intel firmware dumps extracted from that owner's own unit under
`hwdump/`, `analysis/` and `autoport-logs/` (see [Licence](#licence)).

> ## ⚠️ WARNING — read this before you flash anything
>
> **This firmware has never run on real hardware. It has only been compiled.**
> Flashing it can permanently brick your laptop.
>
> - A first-ever coreboot port for a new board **usually does not boot** on the
>   first attempt. Expect several flash-and-test cycles.
> - **You need an external SPI flash programmer** (CH341A, a Raspberry Pi, an
>   FT2232H/FT232H board, a Bus Pirate, …) with a SOIC-8 clip. The running
>   vendor firmware **locks internal flashing** (BIOS Lock Enable is enforced by
>   SMM — verified on this board), so `flashrom` on the live system cannot do
>   the first write, and **cannot recover a bad flash.**
> - **Make and keep a verified backup of your own vendor firmware first.** Read
>   the chip twice and compare the hashes before you write anything. If a flash
>   fails, that backup is the only thing that brings the laptop back.
> - The **embedded-controller firmware lives on the BIOS chip** (first 0x30000
>   bytes). It must be preserved — see [Flashing](#flashing). Erasing it can
>   stop the laptop powering on at all.
> - There is **no warranty**. You are responsible for your own hardware. If you
>   are not comfortable recovering a bricked board with a programmer, **do not
>   flash this.**
>
> Everything here is provided for people doing their own firmware development on
> hardware they own.

## Status

| Area | State |
|---|---|
| Build | Compiles with the coreboot toolchain: native (blob-free) raminit, libgfxinit graphics, SeaBIOS payload, CPU microcode |
| Boot | **Never attempted.** No hardware testing of any kind. |
| Flash map | `board.fmd` reserves the EC-firmware area; MRC cache and CBFS follow it |
| GPIO | All 76 pins match the vendor register dump |
| USB | Mapped from vendor data; overcurrent pins and three ports unverified |
| Graphics | Panel (eDP), HDMI (DDI C), VGA; NVIDIA GPU left powered off |
| SATA | Ports 0, 4, 5 enabled; which is the HDD bay is unconfirmed (probably 4) |
| EC | New ACPI for battery, AC, lid, brightness keys; EC memory window set in bootblock |
| Not done | ACPI fan/thermal zone, most Fn hotkeys, Toshiba HCI devices, NVIDIA power-on, S3/S4/S5 EC handling |

See [`docs/board-wiring.md`](docs/board-wiring.md) and
[`docs/ec-interface.md`](docs/ec-interface.md) for the evidence behind every
decision, and [`Documentation/satellite_l50_a.md`](Documentation/satellite_l50_a.md)
for the coreboot-style board page.

## Hardware

- **Mainboard:** Toshiba "VG10S", released 2013
- **CPU:** Intel Core i7-4700MQ (Haswell, socketed rPGA947)
- **Chipset:** Intel HM86 (Lynx Point)
- **Memory:** 2× DDR3 SO-DIMM, SPD at SMBus 0x50 and 0x52
- **Graphics:** Intel HD 4600 (eDP 1366×768 AUO panel, HDMI, VGA) + NVIDIA GT 740M (Optimus)
- **Audio:** IDT 92HD99BXX
- **EC:** ITE IT85xx family (exact part unconfirmed); firmware stored on the BIOS chip
- **Flash:** two SOIC-8 SPI chips — 2 MiB (descriptor + Intel ME) and 4 MiB (BIOS region)

## Building

This board directory is meant to drop into a coreboot tree:

```sh
git clone https://review.coreboot.org/coreboot
cd coreboot
git submodule update --init --checkout
cp -r /path/to/this/repo/src/mainboard/toshiba/satellite_l50_a \
      src/mainboard/toshiba/
cp -r /path/to/this/repo/Documentation/satellite_l50_a.md \
      Documentation/mainboard/toshiba/
make crossgcc-i386 CPUS=$(nproc)      # one-time toolchain build
```

Then configure (`make menuconfig`): vendor **Toshiba → Satellite L50-A**,
native raminit, SeaBIOS payload. The build needs two files extracted from a
vendor dump. The ones from the unit this port was developed on **are**
included in this repo (published at the owner's direction):

- a flash descriptor (`analysis/blobs/descriptor.bin`, also the first 4 KiB of
  `hwdump/flash/chip0-partial.bin`), for `CONFIG_IFD_BIN_PATH`;
- an Intel VBT (`analysis/blobs/vbt.bin`, also `hwdump/video/vbt.bin`),
  for `CONFIG_INTEL_GMA_VBT_FILE`.

Use your own machine's copies when flashing your own laptop where possible;
these are this specific unit's dumps.

`util/collect-hwinfo.sh` is the read-only script that gathers the hardware data
a port like this needs, if you want to redo it on your own unit.

## Flashing

The 6 MiB `build/coreboot.rom` spans both chips. Only the 4 MiB BIOS chip is
written, and its first 0x30000 bytes (the EC firmware) must come from your
vendor backup:

```sh
# vendor-chip1.bin = a verified 4 MiB read of the BIOS chip (read twice, compare!)
python3 util/make-chip1-image.py vendor-chip1.bin build/coreboot.rom chip1-coreboot.bin
# then, with an EXTERNAL programmer only:
#   flashrom -p <your_programmer> -w chip1-coreboot.bin
# keep vendor-chip1.bin forever; it is your recovery image.
```

`make-chip1-image.py` refuses to run unless the layout matches, so it will not
silently destroy the EC firmware.

## Licence

The coreboot board sources (`src/`, `Documentation/`) are
`GPL-2.0-only`, matching coreboot. The utilities and notes are under the same
licence. See [`LICENSE`](LICENSE).

**Vendor/Intel firmware dumps — deliberate exception.** Despite the GPL
licence above applying only to the new board code, this repository also
contains, at the explicit direction of the owner of the machine they were
extracted from ("my PC, my hardware, my rules"; the owner states they do not
use Windows), the complete dumps previously withheld:

- `hwdump/flash/bios-chip1-read1.bin` / `-read2.bin` — vendor BIOS + EC
  firmware (AMI Aptio, Toshiba BIOS 1.70 / EC 1.30), 4 MiB chip;
- `hwdump/flash/chip0-partial.bin` — descriptor chip (ME area unreadable);
- `analysis/blobs/descriptor.bin`, `analysis/blobs/vbt.bin`,
  `hwdump/video/igd-optionrom.bin`, EDID/SPD dumps — Intel/machine blobs;
- `hwdump/acpi/` (raw tables, including `MSDM` and `SLIC`),
  `analysis/acpi-decompiled/` (`.dat`/`.dsl`), `hwdump/dmidecode.txt`
  (serial numbers) and the rest of `hwdump/`, `analysis/` (including
  `chip1-coreboot-UNTESTED.bin`) and `autoport-logs/`.

Those dumps are **proprietary copyright material of their respective owners
(Toshiba/AMI/Intel/Microsoft and others) and are not GPL-licensed**; no
licence is granted by them. They are published solely as dumps from the
repo owner's own hardware for research, repair and interoperability. All
rights in them remain with their owners. The `MSDM` Windows licence data,
`SLIC` and DMI serials are included in full at the owner's explicit request,
knowing they are now public. `LICENSE` (GPL-2.0) does not cover any file
under `hwdump/`, `analysis/` or `autoport-logs/`.

## Provenance

This port was produced with substantial help from an AI coding agent (Claude,
via Claude Code), working from read-only data collected on one physical unit.
**None of it has been validated on hardware.** Treat every value as a
hypothesis until a board with a programmer proves otherwise.

If you submit any of this upstream to coreboot, note that coreboot's
contribution rules require an `AI-generated` tag in commit messages for
generated code and **forbid** AI `Co-authored-by:` trailers — reformat
accordingly for Gerrit.
