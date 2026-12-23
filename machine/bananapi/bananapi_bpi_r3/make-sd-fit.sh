#!/bin/bash
# SPDX-License-Identifier: GPL-2.0
# Build a separate SD FIT without changing the shared sysroot or RAM image.
set -euo pipefail
umask 077
build=$1
initrd=$2
output=$3
work=$(mktemp -d "$build/sd.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
root=$work/root
mkdir "$root"
xz -dc "$initrd" | (cd "$root" && cpio -id --quiet --no-preserve-owner)
mkdir -p "$root/var/lock"
sed -i 's/ONIE RAM rescue/ONIE SD rescue (storage enabled)/' "$root/etc/issue"

if (( $# == 4 )); then
    # Import only the operator-selected environment tools and slot profile.
    # The stock ONIE BusyBox applets expect MTD. Keep musl private to these
    # two commands so the rest of ONIE continues to use its own libc.
    source_root=$4
    for path in etc/fw_env.config etc/openwrt-onie.slot opt-env/fw_printenv \
                opt-env/libc.so opt-env/libgcc_s.so.1; do
        if [[ ! -f "$source_root/$path" || ! -s "$source_root/$path" || -L "$source_root/$path" ]]; then
            echo "Missing or invalid SD input: $path" >&2
            exit 1
        fi
        install -D -m 0600 "$source_root/$path" "$root/$path"
    done
    chmod 0700 "$root/opt-env/"{fw_printenv,libc.so}
    ln -s fw_printenv "$root/opt-env/fw_setenv"
    for tool in fw_printenv fw_setenv; do
        wrapper="$root/usr/sbin/$tool"
        rm -f "$wrapper"
        printf '%s\n' '#!/bin/sh' \
            "exec /opt-env/libc.so --library-path /opt-env /opt-env/$tool \"\$@\"" > "$wrapper"
        chmod 0755 "$wrapper"
    done
fi

(cd "$root" && find . -print0 | LC_ALL=C sort -z |
    cpio --quiet --null -o -H newc --owner=0:0) |
    xz --check=crc32 -8 > "$work/rescue.initrd"
ln -s "$build/onie.vmlinuz" "$work/onie.vmlinuz"
ln -s "$build/rescue-sd.dtb" "$work/rescue.dtb"
sed 's/RAM rescue/SD rescue/g' "$(dirname "$0")/rescue.its" > "$work/rescue.its"
mkimage -f "$work/rescue.its" "$work/image.itb"
mv "$work/image.itb" "$output"
