# coreboot port for the Toshiba Satellite L50-A (board VG10S)

An **in-progress, never-booted** coreboot port for the Toshiba Satellite L50-A
laptop (Haswell, i7-4700MQ, HM86 Lynx Point). This repository holds the board
source, documentation, and the reverse-engineering notes the port was built
from.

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
native raminit, SeaBIOS payload. The build needs two files extracted from *your
own* machine — they are **not** in this repo and must never be committed:

- a flash descriptor (`ifdtool -d` on your vendor dump, or the first 4 KiB of
  the descriptor+ME chip), for `CONFIG_IFD_BIN_PATH`;
- an Intel VBT (`vbt.bin` from `/sys/kernel/debug/dri/0/i915_vbt` on the running
  machine), for `CONFIG_INTEL_GMA_VBT_FILE`.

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

No proprietary firmware is included. This port was written from facts about the
hardware (register values, offsets, ACPI structure). It does **not** contain
vendor BIOS, EC, Intel ME, descriptor, or VBT code; those stay on your own
machine. Decompiled vendor tables were used only as a private reference and are
deliberately not published.

## Provenance

This port was produced with substantial help from an AI coding agent (Claude,
via Claude Code), working from read-only data collected on one physical unit.
**None of it has been validated on hardware.** Treat every value as a
hypothesis until a board with a programmer proves otherwise.

If you submit any of this upstream to coreboot, note that coreboot's
contribution rules require an `AI-generated` tag in commit messages for
generated code and **forbid** AI `Co-authored-by:` trailers — reformat
accordingly for Gerrit.
