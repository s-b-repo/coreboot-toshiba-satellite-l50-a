#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Compose the image for the Toshiba Satellite L50-A's 4 MiB BIOS chip (chip 1).

The 6 MiB coreboot.rom covers both flash chips. Chip 1 holds flash offsets
0x200000-0x5fffff. Its first 0x30000 bytes are the ITE EC firmware (two
identical copies), which coreboot does not provide, so they are taken from the
vendor backup. Everything after that comes from coreboot.rom.

Usage:
    make-chip1-image.py <vendor-chip1-backup.bin> <coreboot.rom> <output.bin>

The result has never been booted. Flash it only with an external programmer
and with the vendor backup at hand.
"""
import hashlib
import sys

CHIP1_OFFSET = 0x200000
CHIP1_SIZE = 0x400000
EC_SIZE = 0x30000
EC_COPY = 0x18000


def die(msg):
    sys.exit("ERROR: " + msg)


def main():
    if len(sys.argv) != 4:
        die(__doc__)
    vendor = open(sys.argv[1], "rb").read()
    rom = open(sys.argv[2], "rb").read()

    if len(vendor) != CHIP1_SIZE:
        die("vendor backup is %d bytes, expected %d" % (len(vendor), CHIP1_SIZE))
    if len(rom) != CHIP1_OFFSET + CHIP1_SIZE:
        die("coreboot.rom is %d bytes, expected %d" % (len(rom), CHIP1_OFFSET + CHIP1_SIZE))

    ec = vendor[:EC_SIZE]
    if ec[:EC_COPY] != ec[EC_COPY:]:
        die("the two EC firmware copies in the vendor backup differ")
    if b"ITE EC-V" not in ec[:0x100]:
        die("no ITE EC signature at the start of the vendor backup")
    if vendor[EC_SIZE + 40 : EC_SIZE + 44] != b"_FVH":
        die("vendor backup does not look like the expected layout (no firmware volume at 0x30000)")

    core = rom[CHIP1_OFFSET:]
    reserved = core[:EC_SIZE]
    if reserved.strip(b"\xff"):
        die("coreboot.rom has data in the EC area; the flash map is wrong")
    if b"__FMAP__" not in core[EC_SIZE:]:
        die("no FMAP found in the coreboot part of the image")
    # x86 reset vector: the last 16 bytes must contain code, not erased flash.
    if not core[-16:].strip(b"\xff"):
        die("no reset vector at the top of coreboot.rom")

    out = ec + core[EC_SIZE:]
    assert len(out) == CHIP1_SIZE
    open(sys.argv[3], "wb").write(out)
    print("EC firmware kept from vendor backup: 0x000000-0x%06x (sha256 %s...)"
          % (EC_SIZE - 1, hashlib.sha256(ec).hexdigest()[:16]))
    print("coreboot part:                       0x%06x-0x%06x" % (EC_SIZE, CHIP1_SIZE - 1))
    print("wrote %s, %d bytes, sha256 %s" % (sys.argv[3], len(out), hashlib.sha256(out).hexdigest()))
    print("UNTESTED image: external programmer only, keep the vendor backup.")


if __name__ == "__main__":
    main()
