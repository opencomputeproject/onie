#!/bin/sh

#  Copyright (C) 2013 Dustin Byford <dustin@cumulusnetworks.com>
#  Copyright (C) 2014 Curt Brune <curt@cumulusnetworks.com>
#  Copyright (C) 2017 Nikolay Shopik <shopik@nvcube.net>
#
#  SPDX-License-Identifier:     GPL-2.0

cmd="$1"

. /lib/onie/functions

name=dropbear
daemon=/usr/sbin/$name

[ -x $daemon ] || exit 0

ARGS="-m -B"

RSA_KEY=/etc/dropbear/dropbear_rsa_host_key
ECDSA_KEY=/etc/dropbear/dropbear_ecdsa_host_key
ED25519_KEY=/etc/dropbear/dropbear_ed25519_host_key

[ -r /lib/onie/dropbear-arch ] && . /lib/onie/dropbear-arch

# True for a P-256 ECDSA or 1024-bit RSA key.  dropbear before 2026.95
# can leak a P-256 key through signature timing (CVE-2026-146431), so a
# saved key of that kind must not stay in use.
is_weak_key() {
    dropbearkey -y -f "$1" 2> /dev/null | \
        grep -qE '^(ecdsa-sha2-nistp256 |ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAAgQ)'
}

get_keys() {
    # If keys are already present just return
    [ -r "$ED25519_KEY" ] && [ -r "$ECDSA_KEY" ] && [ -r "$RSA_KEY" ] && return 0

    get_keys_arch || {
        # If problems just make new keys in ramdisk
        # genereate ed25519 key
        dropbearkey -t ed25519 -f $ED25519_KEY > /dev/null 2>&1
        # genereate ecdsa key
        dropbearkey -t ecdsa -s 384 -f $ECDSA_KEY > /dev/null 2>&1
        # genereate rsa key
        dropbearkey -t rsa -s 2048 -f $RSA_KEY > /dev/null 2>&1
    }
}

case $cmd in
    start)
        killall $name > /dev/null 2>&1
        log_begin_msg "Starting: $name ssh daemon"
        get_keys
        cd / && $daemon $ARGS
        log_end_msg
        ;;
    stop)
        log_begin_msg "Stopping: $name ssh daemon"
        killall $name > /dev/null 2>&1
        log_end_msg
        ;;
    *)
        
esac
