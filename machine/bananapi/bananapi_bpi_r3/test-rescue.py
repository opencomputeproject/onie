#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0
"""Check a locally built BPI-R3 FIT, optionally boot its payload on QEMU virt."""

import argparse
import gzip
import hashlib
import lzma
from pathlib import Path
import selectors
import subprocess
import tempfile
import time


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def prop(blob, node, name, fmt="s"):
    return subprocess.check_output(
        ["fdtget", "-t", fmt, blob, node, name], text=True
    ).strip()


def number(blob, node, name):
    return int(prop(blob, node, name, "x"), 16)


def check_dtb(dtb, sd=False):
    require(prop(dtb, "/", "compatible").split()[0] == "bananapi,bpi-r3",
            "wrong board")
    require(prop(dtb, "/chosen", "stdout-path") == "serial0:115200n8",
            "wrong serial console")

    def symbol(name):
        return prop(dtb, "/__symbols__", name)

    def enabled(node):
        # Check the node exists before defaulting an absent status to okay.
        subprocess.check_call(["fdtget", "-p", dtb, node],
                              stdout=subprocess.DEVNULL)
        status = subprocess.check_output(
            ["fdtget", "-d", "okay", dtb, node, "status"], text=True)
        return status.strip() in ("okay", "ok")

    for name in ("uart0", "eth", "gmac0", "switch", "pwm", "fan"):
        require(enabled(symbol(name)), "disabled " + name)
    mmc = symbol("mmc0")
    if sd:
        require(enabled(mmc) and number(dtb, mmc, "bus-width") == 4 and
                number(dtb, mmc, "max-frequency") == 52000000,
                "wrong SD controller configuration")
        props = subprocess.check_output(["fdtget", "-p", dtb, mmc],
                                        text=True).split()
        require("cap-sd-highspeed" in props and "non-removable" not in props,
                "expected removable SD")
    else:
        require(prop(dtb, mmc, "status") == "disabled", "unexpected MMC")
    for name in ("spi0", "spi1", "gmac1", "wifi", "ssusb", "pcie"):
        require(prop(dtb, symbol(name), "status") == "disabled",
                "unexpected enabled node " + name)
    switch = symbol("switch")
    require(prop(dtb, switch, "compatible") == "mediatek,mt7531",
            "wrong switch")
    ports = switch + "/ports"
    nodes = subprocess.check_output(["fdtget", "-l", dtb, ports],
                                    text=True).split()
    active = []
    for name in nodes:
        path = ports + "/" + name
        if enabled(path):
            active.append((number(dtb, path, "reg"), prop(dtb, path, "label")))
    require(sorted(active) == [(0, "wan"), (6, "cpu")],
            "unexpected ports: " + str(active))
    require(number(dtb, ports + "/port@6", "ethernet") ==
            number(dtb, symbol("gmac0"), "phandle"), "wrong CPU port")


def extract(fit, work, sd=False, local=False):
    machine = "bananapi_bpi_r3"
    require(prop(fit, "/configurations", "default") == machine,
            "wrong default configuration")
    config = "/configurations/" + machine
    parts = [("kernel", "kernel", "gzip", 0x44000000, 0x48000000),
             ("fdt", "flat_dt", "none", 0x48000000, 0x49000000),
             ("ramdisk", "ramdisk", "none", 0x49000000, 0x58000000)]
    for index, (key, kind, compression, load, limit) in enumerate(parts):
        require(prop(fit, config, key) == key, "wrong " + key + " reference")
        node = "/images/" + key
        if key != "fdt":
            require(prop(fit, node, "os") == "linux", "bad " + key + " OS")
        for name, value in (("arch", "arm64"), ("type", kind),
                            ("compression", compression)):
            require(prop(fit, node, name) == value, "bad " + key + " " + name)
        require(number(fit, node, "load") == load, "bad load address")
        path = work / key
        subprocess.check_call(["dumpimage", "-T", "flat_dt", "-p", str(index),
                               "-o", path, fit], stdout=subprocess.DEVNULL)
        data = path.read_bytes()
        hash_node = node + "/hash-1"
        require(prop(fit, hash_node, "algo") == "sha256", "wrong hash algorithm")
        expected = bytes(int(x, 16) for x in
                         prop(fit, hash_node, "value", "bx").split())
        require(hashlib.sha256(data).digest() == expected, "bad " + key + " hash")
        if key == "kernel":
            require(number(fit, node, "entry") == load, "bad entry point")
            data = gzip.decompress(data)
            require(data[56:60] == b"ARM\x64", "bad ARM64 Image")
            # The arm64 header includes memory used by the kernel BSS.
            size = int.from_bytes(data[16:24], "little")
            require(0 < size <= limit - load, "kernel memory overlap")
            (work / "Image").write_bytes(data)
        require(0 < len(data) <= limit - load, "invalid size for " + key)
    check_dtb(work / "fdt", sd)
    cpio = lzma.decompress((work / "ramdisk").read_bytes())
    files = set(subprocess.check_output(
        ["cpio", "--quiet", "-it"], input=cpio).decode().splitlines())
    if sd:
        require({"var/lock", "bin/onie-nos-install"} <= files,
                "missing SD rescue tools")
    private = {"etc/fw_env.config", "etc/openwrt-onie.slot", "opt-env",
               "opt-env/fw_printenv", "opt-env/fw_setenv", "opt-env/libc.so",
               "opt-env/libgcc_s.so.1"}
    require(private & files == (private if local else set()),
            "unexpected SD enrollment files")
    table = subprocess.check_output(
        ["cpio", "--quiet", "-i", "--to-stdout", "etc/inittab"], input=cpio)
    require(table == Path(__file__).with_name("rootconf").joinpath(
        "sysroot-etc/inittab").read_bytes(), "unexpected init services")
    print("PASS: FIT hashes, load ranges, BPI-R3 device tree and rescue init")


def smoke(work, qemu, sd=False, local=False):
    # Deliberately omit boot_reason. The serial-only default must be safe.
    cmd = [qemu, "-M", "virt,gic-version=3", "-cpu", "cortex-a53", "-m", "1024",
           "-nodefaults", "-no-user-config", "-no-reboot", "-display", "none",
           "-monitor", "none", "-serial", "stdio", "-nic", "none",
           "-kernel", work / "Image", "-initrd", work / "ramdisk",
           "-append", "console=ttyAMA0,115200"]
    # QEMU virt has no MediaTek controller. Check the kernel class instead.
    checks = b'test ! -e /dev/mmcblk0 && '
    if sd:
        checks += (b'test -d /sys/class/mmc_host && test -w /var/lock && '
                   b'command -v onie-nos-install >/dev/null && ')
    else:
        checks += b'test ! -e /sys/class/mmc_host && '
    if local:
        # Exercise both redundant copies on tmpfs. No disks are attached.
        checks += (b'test -s /etc/openwrt-onie.slot && test -s /etc/fw_env.config && '
                   b'dd if=/dev/zero of=/tmp/env bs=4096 count=2 && '
                   b'echo /tmp/env 0x0 0x1000 0x1000 >/tmp/cfg && '
                   b'echo /tmp/env 0x1000 0x1000 0x1000 >>/tmp/cfg && '
                   b'fw_setenv -c /tmp/cfg example one && '
                   b'fw_setenv -c /tmp/cfg example two && '
                   b'test "$(fw_printenv -c /tmp/cfg -n example)" = two && ')
    command = (b'set -x; test "$(onie-sysinfo -p)" = arm64-bananapi_bpi_r3-r0 && '
               b'test "$(onie-sysinfo -l)" = u-boot && '
               b'test "$(uname -m)" = aarch64 && test ! -e /proc/mtd && '
               b'test -d /sys/class/net/lo && ' + checks +
               b'test -r /proc/net/tcp && test -r /proc/net/tcp6 && '
               b'awk \'$4 == "0A" {exit 1}\' /proc/net/tcp /proc/net/tcp6 && '
               b'command -v pidof >/dev/null && ! pidof dropbear telnetd discover && '
               b'set +x && echo r3-"rescue"-passed || echo r3-"rescue"-failed\r')
    deadline = time.monotonic() + 120
    log = b""
    sent = False
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT) as guest:
        try:
            with selectors.DefaultSelector() as selector:
                selector.register(guest.stdout, selectors.EVENT_READ)
                while time.monotonic() < deadline:
                    if not selector.select(1):
                        continue
                    chunk = guest.stdout.read1(8192)
                    if not chunk:
                        break
                    log = (log + chunk)[-16384:]
                    if b"Kernel panic" in log or b"r3-rescue-failed" in log:
                        break
                    if not sent and b"activate this console" in log:
                        guest.stdin.write(b"\r")
                        guest.stdin.flush()
                        sent = True
                    if sent and b"ONIE" in log and b"# " in log and command:
                        guest.stdin.write(command)
                        guest.stdin.flush()
                        command = None
                    if b"r3-rescue-passed" in log:
                        print("PASS: QEMU virt boot and ONIE serial shell")
                        return
        finally:
            if guest.poll() is None:
                guest.terminate()
        raise RuntimeError(log[-1800:].decode(errors="replace"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fit", type=Path)
    parser.add_argument("--qemu", metavar="QEMU_SYSTEM_AARCH64")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--sd", action="store_true", help="check the SD rescue FIT")
    modes.add_argument("--sd-local", action="store_true",
                       help="expect private installer inputs in the SD FIT")
    args = parser.parse_args()
    sd = args.sd or args.sd_local
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        extract(args.fit, work, sd, args.sd_local)
        if args.qemu:
            smoke(work, args.qemu, sd, args.sd_local)
