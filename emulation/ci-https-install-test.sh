#!/bin/bash

#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0

#
# CI harness: certificate-verified https:// installer downloads
# (HTTPS_ENABLE=yes images).
#
# Boots the ONIE kernel/initrd directly under QEMU in install mode, once per
# case, with install_url= pointing at a host server, and checks what ONIE does
# with it.  The "installer" is a two-line script, so a case ends at "NOS
# install successful" (accepted) or at exec_installer's https diagnostic
# (refused); nothing is written to a disk.
#
# The test PKI is made here with the host's openssl.  Unless CA_OVERLAY=no,
# the test CA is added to a copy of the initrd as /usr/ssl/certs/<hash>.0 by
# an appended cpio, so the image under test stays as built.  The same cpio
# adds /etc/hosts names for the host (10.0.2.2) and points the image's NTP
# fallback servers (onie_https_ntp_servers; QEMU user-net DHCP offers no option
# 42, so the fallback is what ONIE uses) at a host SNTP responder or a dead port.
#
#   T0  http:// control                                  -> installs
#   T1  https://<name>, test CA, RTC 2001, NTP answers   -> installs; NTP set the clock
#   T1b https://10.0.2.2 (IP literal), test CA           -> installs
#   T2  https:// cert from an unknown CA                 -> refused, "unable to get local issuer"
#   T3  RTC 2001, no NTP answer, cert issued after build -> refused, "not yet valid" + clock hint
#   T4  cert for another host name                       -> refused, "hostname mismatch"
#   T4b https://10.0.2.2, cert without that address      -> refused, "IP address mismatch"
#   T5  T2's server, then "onie-nos-install -k" on the console -> warns, installs
#   T6  rescue mode, "onie-self-update -k" to T2's server on the console -> warns, updates
#
# How to read this: one PASS/FAIL line per check, then "RESULT: PASS|FAIL".
# A refused case that shows "NOS install successful" means certificates are not
# checked at all; T0 failing means the harness (not HTTPS) is broken.
#
# Usage:  ci-https-install-test.sh <vmlinuz> <initrd> [timeout-per-case]
# Env:    WORKDIR=<dir>  SERIAL_PREFIX=<path-prefix>  KEEP=1
#         CA_DIR=<dir with ca.pem + ca.key>  use this test CA instead of a new one
#         CA_OVERLAY=no   do not add the test CA to the initrd (the image must
#                         already trust it, e.g. built with HTTPS_CA_EXTRA)
#         CASES="T0 T1 ..." run only these cases
#
# Requires: qemu-system-x86_64, python3, openssl, cpio, xz.

set -uo pipefail

VMLINUZ="${1:?usage: ci-https-install-test.sh <vmlinuz> <initrd> [timeout]}"
INITRD="${2:?need initrd}"
TIMEOUT="${3:-240}"
for f in "$VMLINUZ" "$INITRD"; do
    [ -r "$f" ] || { echo "ERROR: not readable: $f" >&2; exit 2; }
done
HERE="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${WORKDIR:-$(mktemp -d)}"; mkdir -p "$WORKDIR"
WORKDIR="$(cd "$WORKDIR" && pwd)"
SERIAL_PREFIX="${SERIAL_PREFIX:-$WORKDIR/https}"
mkdir -p "$(dirname "$SERIAL_PREFIX")"
CA_OVERLAY="${CA_OVERLAY:-yes}"
CASES="${CASES:-T0 T1 T1b T2 T3 T4 T4b T5 T6}"
ACCEL="accel=kvm:tcg"
CONSOLE="console=tty0 console=ttyS0,115200n8"
if [ -w /dev/kvm ]; then SMP=2; else SMP=1; fi

NAME=onie-https-test.example
HTTP_PORT=8930 GOOD_PORT=8931 UNKNOWN_PORT=8932 WRONG_PORT=8933 SNTP_PORT=8934 DEAD_PORT=8935
WAN=10.0.2.2

echo "== ONIE https install-test =="
echo "   vmlinuz : $VMLINUZ"
echo "   initrd  : $INITRD"
echo "   workdir : $WORKDIR"
echo "   accel   : kvm:tcg ($([ -w /dev/kvm ] && echo KVM || echo TCG)), ${SMP} vcpu"

cleanup() {
    [ -n "${SRV_PID:-}" ] && kill "$SRV_PID" 2>/dev/null
    [ -n "${QPID:-}" ] && kill "$QPID" 2>/dev/null
    [ -n "${KEEP:-}" ] || rm -rf "$WORKDIR"
}
trap cleanup EXIT

# ---- the image must be an HTTPS_ENABLE build ----
conf="$(xz -dc "$INITRD" | cpio -i --quiet --to-stdout 'etc/machine-build.conf' 2>/dev/null)"
if ! grep -q '^onie_https=yes' <<<"$conf"; then
    echo "ERROR: $INITRD is not an HTTPS_ENABLE=yes image (no onie_https=yes in machine-build.conf)" >&2
    exit 2
fi
build_epoch="$(sed -n 's/^onie_build_epoch=//p' <<<"$conf")"
echo "   built   : $(date -u -d "@$build_epoch")"

# ---- test PKI ----
PKI="$WORKDIR/pki"; mkdir -p "$PKI"
mkcert() {  # <name> <signing-ca> <SAN>
    openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$1" \
        -keyout "$PKI/$1.key" -out "$PKI/$1.csr" 2>/dev/null &&
    printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\n' "$3" > "$PKI/$1.ext" &&
    openssl x509 -req -in "$PKI/$1.csr" -CA "$PKI/$2.pem" -CAkey "$PKI/$2.key" \
        -CAcreateserial -days 30 -extfile "$PKI/$1.ext" -out "$PKI/$1.pem" 2>/dev/null
}
mkca() {  # <name>
    openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=ONIE CI $1" \
        -addext basicConstraints=critical,CA:TRUE -addext keyUsage=critical,keyCertSign,cRLSign \
        -keyout "$PKI/$1.key" -out "$PKI/$1.pem" 2>/dev/null
}
if [ -n "${CA_DIR:-}" ]; then
    cp "$CA_DIR/ca.pem" "$CA_DIR/ca.key" "$PKI/" || exit 2
else
    mkca ca || { echo "ERROR: openssl could not make the test CA" >&2; exit 2; }
fi
mkca other || exit 2
# Issued now, so after the image was built (T3 relies on that).
mkcert good ca "DNS:$NAME,IP:$WAN" || exit 2
mkcert unknown other "DNS:$NAME,IP:$WAN" || exit 2
mkcert wrong ca "DNS:wrong.example" || exit 2

# ---- the installer and the servers ----
SERVE="$WORKDIR/serve"; mkdir -p "$SERVE"
printf '#!/bin/sh\necho "https-test installer ran"\nexit 0\n' > "$SERVE/installer"
# An ONIE updater is recognised by this cookie in its first 100 lines.
printf '#!/bin/sh\n# ONIE-UPDATER-COOKIE\necho "https-test updater ran"\nexit 0\n' > "$SERVE/updater"
python3 -I "$HERE/https-test-helper.py" serve "$SERVE" $HTTP_PORT $SNTP_PORT \
    "$GOOD_PORT=$PKI/good.pem,$PKI/good.key" \
    "$UNKNOWN_PORT=$PKI/unknown.pem,$PKI/unknown.key" \
    "$WRONG_PORT=$PKI/wrong.pem,$PKI/wrong.key" 2>"$WORKDIR/serve.log" &
SRV_PID=$!
for _ in $(seq 1 50); do grep -q '^ready' "$WORKDIR/serve.log" && break; sleep 0.2; done
grep -q '^ready' "$WORKDIR/serve.log" || { echo "ERROR: servers did not start"; cat "$WORKDIR/serve.log"; exit 2; }

# ---- initrd copies: <ntp> = live | dead ----
mkinitrd() {
    local ntp="$1" root="$WORKDIR/overlay-$1"
    mkdir -p "$root/etc" "$root/usr/ssl/certs"
    printf '127.0.0.1 localhost\n%s %s wrong.example\n' "$WAN" "$NAME" > "$root/etc/hosts"
    if [ "$ntp" = live ]; then servers="$WAN:$SNTP_PORT"; else servers="$WAN:$DEAD_PORT"; fi
    sed -e "s/^onie_https_ntp_servers=.*/onie_https_ntp_servers=\"$servers\"/" <<<"$conf" > "$root/etc/machine-build.conf"
    if [ "$CA_OVERLAY" = yes ]; then
        cp "$PKI/ca.pem" "$root/usr/ssl/certs/$(openssl x509 -noout -hash -in "$PKI/ca.pem").0"
    fi
    ( cd "$root" && find . | cpio -o -H newc --quiet --owner 0:0 ) | \
        xz --check=crc32 --lzma2=dict=1MiB > "$WORKDIR/overlay-$ntp.cpio.xz"
    cat "$INITRD" "$WORKDIR/overlay-$ntp.cpio.xz" > "$WORKDIR/initrd-$ntp"
}
mkinitrd live && mkinitrd dead || { echo "ERROR: could not make the test initrds"; exit 2; }

# ---- one boot ----
# run_case <name> <initrd: live|dead> <rtc> <url> <stop-regex> [<console-command> <done-regex>]
# Boots in install mode, or in $REASON mode if set.
run_case() {
    local name="$1" ntp="$2" rtc="$3" url="$4" stop_re="$5" cmd="${6:-}" done_re="${7:-}"
    local log="${SERIAL_PREFIX}-$name.log" t=0 sock="$WORKDIR/$name.sock"
    : > "$log"
    echo
    echo "== $name: $url (rtc $rtc, ntp $ntp) =="
    local serial=(-serial "file:$log")
    [ -n "$cmd" ] && serial=(-chardev "socket,id=s0,path=$sock,server=on,wait=off" -serial chardev:s0)
    qemu-system-x86_64 \
        -machine pc,${ACCEL} -m 1024 -smp "$SMP" -rtc "base=$rtc" \
        -kernel "$VMLINUZ" -initrd "$WORKDIR/initrd-$ntp" \
        -append "quiet ${CONSOLE} boot_env=recovery boot_reason=${REASON:-install} install_url=${url}" \
        -netdev user,id=n0 -device virtio-net,netdev=n0 \
        -display none "${serial[@]}" -no-reboot >"$WORKDIR/$name.qemu" 2>&1 &
    QPID=$!
    if [ -n "$cmd" ]; then
        python3 -I "$HERE/https-test-helper.py" console "$sock" "$log" "$TIMEOUT" \
            "$stop_re" "$cmd" "$done_re"
    else
        while kill -0 "$QPID" 2>/dev/null; do
            grep -Eaq "$stop_re|Kernel panic" "$log" && break
            [ "$t" -ge "$TIMEOUT" ] && break
            sleep 1; t=$((t + 1))
        done
    fi
    sleep 2   # let the lines after the stop marker reach the log
    kill "$QPID" 2>/dev/null; sleep 1; kill -9 "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null
    QPID=
    [ -s "$log" ] || { echo "   qemu output:"; sed 's/^/     /' "$WORKDIR/$name.qemu"; }
}

fail=0
chk() {  # <log-case> <desc> <regex> [absent]
    local log="${SERIAL_PREFIX}-$1.log"
    if grep -Eaq "$3" "$log"; then found=yes; else found=no; fi
    if { [ "${4:-}" != absent ] && [ $found = yes ]; } || { [ "${4:-}" = absent ] && [ $found = no ]; }; then
        echo "   PASS  $1: $2"
    else
        echo "   FAIL  $1: $2  (${4:+no }/$3/)"; fail=1
        sed 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/\r/\n/g' "$log" | grep -avE '^\s*$' | \
            grep -aE 'Info:|Warning:|Failure:|ONIE:|wget|https|WARNING' | tail -15 | sed 's/^/        /'
    fi
}
want() { case " $CASES " in *" $1 "*) return 0 ;; esac; return 1; }
OK='NOS install successful'
REFUSED='https: the clock is'
NOW=utc

if want T0; then
    run_case T0 live $NOW "http://$WAN:$HTTP_PORT/installer" "$OK"
    chk T0 "http control installs" "$OK"
fi
if want T1; then
    run_case T1 live 2001-01-01 "https://$NAME:$GOOD_PORT/installer" "$OK|$REFUSED"
    chk T1 "NTP set the clock" 'Clock set by NTP'
    chk T1 "trusted CA installs" "$OK"
fi
if want T1b; then
    run_case T1b live $NOW "https://$WAN:$GOOD_PORT/installer" "$OK|$REFUSED"
    chk T1b "IP-literal URL installs" "$OK"
fi
if want T2; then
    run_case T2 live $NOW "https://$NAME:$UNKNOWN_PORT/installer" "$OK|$REFUSED"
    chk T2 "unknown CA refused" "$OK" absent
    chk T2 "reason logged" 'not accepted: unable to get local issuer certificate'
fi
if want T3; then
    run_case T3 dead 2001-01-01 "https://$NAME:$GOOD_PORT/installer" "$OK|$REFUSED"
    chk T3 "wrong clock refused" "$OK" absent
    chk T3 "NTP timeout logged" 'No NTP server answered'
    chk T3 "clock raised to the build date" "earlier than this ONIE image's build date"
    chk T3 "reason logged" 'not accepted: certificate is not yet valid'
    chk T3 "clock hint" 'check the clock'
fi
if want T4; then
    run_case T4 live $NOW "https://$NAME:$WRONG_PORT/installer" "$OK|$REFUSED"
    chk T4 "host name mismatch refused" "$OK" absent
    chk T4 "reason logged" 'not accepted: hostname mismatch'
fi
if want T4b; then
    run_case T4b live $NOW "https://$WAN:$WRONG_PORT/installer" "$OK|$REFUSED"
    chk T4b "address mismatch refused" "$OK" absent
    chk T4b "reason logged" 'not accepted: IP address mismatch'
fi
if want T5; then
    run_case T5 live $NOW "https://$NAME:$UNKNOWN_PORT/installer" "$REFUSED" \
        "onie-nos-install -k https://$NAME:$UNKNOWN_PORT/installer" "$OK"
    chk T5 "discovery refused first" 'not accepted: unable to get local issuer certificate'
    chk T5 "-k warns on the terminal" 'WARNING: -k: the certificate'
    chk T5 "-k warning logged" 'INSECURE: not checking the certificate'
    chk T5 "-k installs" "$OK"
fi
if want T6; then
    REASON=rescue run_case T6 live $NOW "none" 'Please press Enter to activate this console' \
        "onie-self-update -k https://$NAME:$UNKNOWN_PORT/updater" 'Firmware update install successful|Success: Firmware update URL'
    chk T6 "-k warns on the terminal" 'WARNING: -k: the certificate'
    chk T6 "-k warning logged" 'INSECURE: not checking the certificate'
    chk T6 "-k updates" 'Firmware update install successful|Success: Firmware update URL'
fi

echo
if [ "$fail" -eq 0 ]; then echo "RESULT: PASS ($CASES)"; exit 0; fi
echo "RESULT: FAIL"; exit 1
