#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Read-only hardware inventory of a machine running its vendor firmware.
# This is the data a coreboot board port starts from.
# Writes nothing to flash, disks or firmware settings.
# Usage (as root on the target):  bash collect-hwinfo.sh /root/hwdump
O=${1:-/root/hwdump}
mkdir -p "$O"/{acpi,audio,video,spd,flash,regs}
cd "$O" || exit 1
run() { local f=$1; shift; "$@" >"$f" 2>&1 || echo "[exit $?]" >>"$f"; }

# --- identity, buses, kernel view
run dmidecode.txt dmidecode
run biosdecode.txt biosdecode
run lspci-nnvvvxxxx.txt lspci -nnvvvxxxx
run lspci-tree.txt lspci -tvnn
run lsusb-tree.txt lsusb -tv
run lsusb-v.txt lsusb -v
run dmesg.txt dmesg
sed -i 's/rootpass=[^ ]*/rootpass=<hidden>/g' dmesg.txt
run cpuinfo.txt cat /proc/cpuinfo
run ioports.txt cat /proc/ioports
run iomem.txt cat /proc/iomem
run interrupts.txt cat /proc/interrupts
run input-devices.txt cat /proc/bus/input/devices
run lsmod.txt lsmod
run hwinfo.txt hwinfo --all
run lshw.txt lshw

# --- ACPI tables (raw). MSDM/SLIC hold the Windows licence key: keep private.
cp -r /sys/firmware/acpi/tables/. acpi/ 2>/dev/null
( cd acpi && sha256sum $(find . -type f | sort) ) >acpi-sha256.txt 2>&1

# --- audio codecs (pin configs become the coreboot hda_verb table)
for c in /proc/asound/card*/codec#*; do
  [ -f "$c" ] && cp "$c" "audio/$(echo "$c" | sed 's|/proc/asound/||; s|/|_|g')"
done
for h in /sys/class/sound/hwC*D*; do
  [ -d "$h" ] || continue
  n=$(basename "$h")
  for a in vendor_id subsystem_id revision_id init_pin_configs driver_pin_configs chip_name vendor_name; do
    [ -r "$h/$a" ] && { echo "== $a"; cat "$h/$a"; } >>"audio/$n.txt" 2>&1
  done
done

# --- panel and graphics
for e in /sys/class/drm/card*-*/edid; do
  [ -s "$e" ] && cp "$e" "video/$(basename "$(dirname "$e")").edid"
done
for s in /sys/class/drm/card*-*/status; do echo "$(dirname "$s" | xargs basename): $(cat "$s")"; done >video/connectors.txt 2>&1
mount -t debugfs none /sys/kernel/debug 2>/dev/null
for d in /sys/kernel/debug/dri/*/i915_vbt; do [ -r "$d" ] && cat "$d" >video/vbt.bin 2>/dev/null && break; done
R=/sys/bus/pci/devices/0000:00:02.0/rom
if [ -e $R ]; then echo 1 >$R; cat $R >video/igd-optionrom.bin 2>video/igd-optionrom.err; echo 0 >$R; fi
R=/sys/bus/pci/devices/0000:01:00.0/rom
if [ -e $R ]; then echo 1 >$R; cat $R >video/nvidia-optionrom.bin 2>video/nvidia-optionrom.err; echo 0 >$R; fi

# --- memory SPD over SMBus (read-only)
modprobe i2c-dev 2>/dev/null; modprobe i2c-i801 2>/dev/null; modprobe at24 2>/dev/null; modprobe ee1004 2>/dev/null
sleep 1
for b in /sys/bus/i2c/devices/i2c-*; do
  grep -qi "SMBus I801" "$b/name" 2>/dev/null || continue
  echo "smbus adapter: $b ($(cat "$b/name"))" >>spd/notes.txt
  for a in 50 51 52 53; do
    [ -e "$b/$(basename "$b" | sed 's/i2c-//')-00$a" ] || echo spd 0x$a >"$b/new_device" 2>/dev/null
  done
done
sleep 1
for e in /sys/bus/i2c/devices/*-005[0-3]/eeprom; do
  [ -r "$e" ] && cat "$e" >"spd/$(basename "$(dirname "$e")").bin" 2>>spd/notes.txt
done
find spd -name '*.bin' -size 0 -delete

# --- chipset registers that describe the board wiring
python3 - <<'PY' >regs/lpc-gpio-pm-rcba.txt 2>&1
import os, struct, mmap
def cfg(bdf):
    return open("/sys/bus/pci/devices/%s/config" % bdf, "rb").read()
lpc = cfg("0000:00:1f.0")
u32 = lambda b, o: struct.unpack_from("<I", b, o)[0]
pmbase = u32(lpc, 0x40) & 0xff80
gpiobase = u32(lpc, 0x48) & 0xff80
rcba = u32(lpc, 0xf0) & 0xffffc000
print("LPC 00:1f.0  PMBASE=%#x GPIOBASE=%#x RCBA=%#x  BIOS_CNTL(0xdc)=%#04x" % (pmbase, gpiobase, rcba, lpc[0xdc]))
print("LPC decode: IOD(0x80)=%#06x IOE(0x82)=%#06x GEN1-4=%s" % (
    struct.unpack_from("<H", lpc, 0x80)[0], struct.unpack_from("<H", lpc, 0x82)[0],
    " ".join("%#010x" % u32(lpc, o) for o in (0x84, 0x88, 0x8c, 0x90))))
def ioblock(base, n, name):
    print("\n== %s I/O block at %#x" % (name, base))
    try:
        fd = os.open("/dev/port", os.O_RDONLY)
        for off in range(0, n, 4):
            v = struct.unpack("<I", os.pread(fd, 4, base + off))[0]
            print("  +%#04x: %08x" % (off, v))
        os.close(fd)
    except Exception as e:
        print("  read failed:", e)
ioblock(gpiobase, 0x80, "GPIO")
ioblock(pmbase, 0x80, "ACPI PM")
print("\n== RCBA at %#x (16 KiB, non-zero dwords only)" % rcba)
try:
    fd = os.open("/dev/mem", os.O_RDONLY | os.O_SYNC)
    m = mmap.mmap(fd, 0x4000, mmap.MAP_SHARED, mmap.PROT_READ, offset=rcba)
    data = bytes(m[:])
    open("rcba.bin", "wb").write(data)
    for off in range(0, 0x4000, 4):
        v = u32(data, off)
        if v:
            print("  +%#06x: %08x" % (off, v))
except Exception as e:
    print("  read failed:", e)
PY
[ -f rcba.bin ] && mv rcba.bin regs/

# --- a few model-specific registers
modprobe msr 2>/dev/null
python3 - <<'PY' >regs/msr.txt 2>&1
import os, struct
names = {0x17: "IA32_PLATFORM_ID", 0x1b: "IA32_APIC_BASE", 0x3a: "IA32_FEATURE_CONTROL", 0x8b: "IA32_BIOS_SIGN_ID",
         0xce: "MSR_PLATFORM_INFO", 0xe2: "MSR_PKG_CST_CONFIG_CONTROL", 0x194: "MSR_FLEX_RATIO", 0x198: "IA32_PERF_STATUS",
         0x1a0: "IA32_MISC_ENABLE", 0x1a2: "MSR_TEMPERATURE_TARGET", 0x1ad: "MSR_TURBO_RATIO_LIMIT", 0x1fc: "MSR_POWER_CTL",
         0x606: "MSR_RAPL_POWER_UNIT", 0x610: "MSR_PKG_POWER_LIMIT", 0x614: "MSR_PKG_POWER_INFO", 0x601: "MSR_VR_CURRENT_CONFIG"}
try:
    fd = os.open("/dev/cpu/0/msr", os.O_RDONLY)
    for a, n in sorted(names.items()):
        try:
            print("%#06x %-28s %016x" % (a, n, struct.unpack("<Q", os.pread(fd, 8, a))[0]))
        except OSError as e:
            print("%#06x %-28s unreadable (%s)" % (a, n, e.strerror))
except Exception as e:
    print("msr device unavailable:", e)
PY

# --- embedded controller RAM, only through the kernel's own interface
modprobe ec_sys 2>/dev/null
if [ -r /sys/kernel/debug/ec/ec0/io ]; then
  xxd /sys/kernel/debug/ec/ec0/io >regs/ec-ram.txt 2>&1
else
  echo "ec_sys debug interface not available in this kernel; EC RAM not dumped" >regs/ec-ram.txt
fi

# --- firmware flash: layout and a read-only copy
run flash/proc-mtd.txt cat /proc/mtd
for m in /sys/class/mtd/mtd[0-9]; do
  [ -d "$m" ] && echo "$(basename "$m"): name=$(cat "$m/name") size=$(cat "$m/size") type=$(cat "$m/type") flags=$(cat "$m/flags")"
done >flash/mtd-sysfs.txt 2>&1
run flash/flashrom-probe.txt flashrom -p internal -V
flashrom -p internal -r flash/vendor-read1.bin >flash/flashrom-read1.txt 2>&1
flashrom -p internal -r flash/vendor-read2.bin >flash/flashrom-read2.txt 2>&1
( cd flash && sha256sum vendor-read*.bin ) >flash/sha256.txt 2>&1

echo "collected $(find . -type f | wc -l) files, $(du -sh . | cut -f1)" | tee SUMMARY.txt
