#!/bin/bash

#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0

#
# CI boot check for the qemu_armv8a ONIE recovery image.
#
# Boots the recovery ISO headlessly under qemu-system-aarch64 ("virt"
# machine, Cortex-A57, AAVMF UEFI firmware), captures the PL011 serial
# console and asserts that ONIE boots past GRUB into its userspace.  There
# is no KVM for aarch64 on an x86 runner, so this runs under TCG and is
# slow; the timeout is generous.
#
# How to read this:
#   PASS lines for "GRUB reached", "ONIE userspace" and "console up", and no
#     kernel panic -> the image boots.
#   "GRUB reached" fails -> the firmware did not boot the ISO (EFI image,
#     ISO layout, firmware).
#   "GRUB reached" passes but "ONIE userspace" fails -> the kernel or initrd
#     did not come up on the serial console; the serial tail shows where it
#     stopped.
#   A QEMU that exits at once is a harness error (exit 2), not a boot result.
#
# Usage:  ci-boot-test-armv8a.sh <recovery.iso> [timeout_secs]
# Env:    SERIAL_LOG=<path>   serial log path (default ./onie-boot-serial-armv8a.log)
#
# Requires on the host: qemu-system-aarch64 and the AAVMF firmware
# (apt: qemu-system-arm qemu-efi-aarch64 ipxe-qemu).

set -uo pipefail

ISO="${1:?usage: ci-boot-test-armv8a.sh <recovery.iso> [timeout_secs]}"
TIMEOUT="${2:-900}"
SERIAL_LOG="${SERIAL_LOG:-onie-boot-serial-armv8a.log}"

# See ci-boot-test.sh: "Info: BIOS mode:" is printed by ONIE's init-arch
# during sysinit and cannot come from GRUB.
READY_BOOT='Please press Enter to activate this console|discover: (ONIE|Rescue)|Starting ONIE Service Discovery'
USERSPACE_UP='Info: BIOS mode:'

[ -r "$ISO" ] || { echo "ERROR: ISO not readable: $ISO" >&2; exit 2; }

CODE=""
for f in /usr/share/AAVMF/AAVMF_CODE.fd /usr/share/qemu-efi-aarch64/QEMU_EFI.fd ; do
    [ -r "$f" ] && { CODE="$f"; break; }
done
[ -n "$CODE" ] || { echo "ERROR: no AAVMF firmware found (apt: qemu-efi-aarch64)" >&2; exit 2; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# The virt machine's flash banks are 64 MiB each.
dd if=/dev/zero of="$work/code.fd" bs=1M count=64 status=none
dd if="$CODE" of="$work/code.fd" conv=notrunc status=none
dd if=/dev/zero of="$work/vars.fd" bs=1M count=64 status=none

qerr="${SERIAL_LOG%.log}-qemu-stderr.log"
: >"$SERIAL_LOG"; : >"$qerr"
echo "== booting $ISO (firmware $CODE, timeout ${TIMEOUT}s)"
qemu-system-aarch64 \
    -machine virt -cpu cortex-a57 -m 2048 -smp 2 \
    -drive if=pflash,format=raw,readonly=on,file="$work/code.fd" \
    -drive if=pflash,format=raw,file="$work/vars.fd" \
    -device virtio-scsi-pci,id=scsi \
    -drive if=none,id=cd,format=raw,readonly=on,file="$ISO" \
    -device scsi-cd,drive=cd \
    -netdev user,id=onienet -device virtio-net-pci,netdev=onienet \
    -display none -serial "file:$SERIAL_LOG" -no-reboot \
    >/dev/null 2>"$qerr" &
qpid=$!
sleep 2
if ! kill -0 "$qpid" 2>/dev/null ; then
    wait "$qpid"; rc=$?
    echo "ERROR: QEMU exited immediately (rc=$rc) -- harness error, not a boot result" >&2
    sed 's/^/   /' "$qerr" >&2
    exit 2
fi
t=0
while kill -0 "$qpid" 2>/dev/null; do
    if grep -Eaq "$READY_BOOT" "$SERIAL_LOG" || grep -aq 'Kernel panic' "$SERIAL_LOG"; then break; fi
    [ "$t" -ge "$TIMEOUT" ] && break
    sleep 1; t=$((t + 1))
done
kill "$qpid" 2>/dev/null; sleep 1; kill -9 "$qpid" 2>/dev/null; wait "$qpid" 2>/dev/null
echo "   (stopped at ${t}s)"

fail=0
chk() {  # <label> <extended-regex>
    if grep -Eaq "$2" "$SERIAL_LOG"; then echo "   PASS  $1"
    else echo "   FAIL  $1   (/$2/)"; fail=1; fi
}
if [ ! -s "$SERIAL_LOG" ]; then
    echo "   FAIL  no serial output captured"; fail=1
else
    chk "GRUB reached"   'GNU GRUB|Booting .ONIE'
    chk "ONIE userspace" "$USERSPACE_UP"
    chk "console up"     "$READY_BOOT"
    if grep -aq 'Kernel panic' "$SERIAL_LOG"; then
        echo "   FAIL  kernel panicked:"; grep -a 'Kernel panic' "$SERIAL_LOG" | sed 's/^/         /'
        fail=1
    fi
fi
if [ "$fail" -ne 0 ]; then
    echo "---- serial tail ($SERIAL_LOG) ----"
    sed 's/\x1b\[[0-9;?]*[A-Za-z]//g' "$SERIAL_LOG" | tr -d '\r' | grep -avE '^\s*$' | tail -25
    echo "RESULT: FAIL"
    exit 1
fi
echo "RESULT: PASS"
