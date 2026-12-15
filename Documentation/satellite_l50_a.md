# Toshiba Satellite L50-A

This page describes work in progress for coreboot on the Toshiba Satellite L50-A, mainboard name "VG10S", released 2013.

Status: work in progress, never booted with coreboot. Nothing on this page has been verified to work with coreboot.

## Specifications

- CPU: Intel Core i7-4700MQ (Haswell, socketed rPGA947)
- Chipset: Intel HM86 (Lynx Point)
- Memory: two DDR3 SO-DIMM slots, SPD at SMBus addresses 0x50 and 0x52
- Graphics: Intel HD Graphics 4600 driving a 1366x768 eDP panel (AUO); NVIDIA GeForce GT 740M (Optimus, on the PEG port)
- Outputs: HDMI, VGA
- Audio: IDT 92HD99BXX HDA codec
- Network: Qualcomm Atheros QCA8171 gigabit Ethernet, QCA9565 Wi-Fi + Bluetooth
- Storage: one 2.5" SATA bay, one SATA optical drive (optical is on SATA port 5)
- Embedded controller: ITE IT85xx family at I/O ports 0x62/0x66, GPE 29, exact part not yet identified
- Vendor firmware: AMI Aptio, Toshiba version 1.70, legacy CSM and UEFI
- Board directory in coreboot: `src/mainboard/toshiba/satellite_l50_a`, generated with `util/autoport` and then corrected by hand

## Required proprietary blobs

Chip 0 holds the Intel flash descriptor (4 KiB) and the Management Engine firmware (2044 KiB). Chip 0 is left untouched.

## Flashing instructions

The laptop has two SOIC-8 SPI flash chips. Chip 0 is 2 MiB and holds the Intel flash descriptor and the Management Engine firmware. Chip 1 is 4 MiB and is entirely the BIOS region (flash offsets 0x200000-0x5fffff).

The first 0x30000 bytes of chip 1 hold the embedded controller firmware (two identical 96 KiB copies). They must be preserved: the flash map in `board.fmd` reserves them as the `EC` region, and the image written to chip 1 has to carry the vendor's bytes there. Do not write `coreboot.rom` to the chip as it is.

The coreboot image is 6 MiB. The image for chip 1 is the vendor's first 0x30000 bytes followed by offsets 0x230000-0x5fffff of `coreboot.rom`. Chip 0 is left untouched.

The vendor firmware sets BIOS Lock, so internal flashing with flashrom does not work from the vendor firmware. The first flash needs an external programmer (for example CH341A at 3.3 V with a SOIC-8 clip) on chip 1.

Always read the chip twice and compare before writing; keep the vendor backup.

## Known Issues

- EC support in coreboot is not written yet.
- The exact embedded controller part has not yet been identified, and it is not known whether it boots from chip 1 or from internal flash.

## Untested

Nothing has been booted with coreboot. The following items are not yet verified:

- which SATA port the HDD bay uses
- USB port mapping
- EC/battery/hotkeys
- suspend/resume
- NVIDIA GPU power control
- internal flashing after coreboot is installed
