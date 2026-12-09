#!/usr/bin/env python3
#
#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0
#
# Host side of emulation/ci-https-install-test.sh.
#
#   https-test-helper.py serve <dir> <http-port> <sntp-port> <port>=<cert>,<key> ...
#       Serve <dir> over plain HTTP on <http-port> and over HTTPS on each
#       <port> with that certificate, and answer SNTP on UDP <sntp-port>
#       with the host's clock.  Runs until killed.
#
#   https-test-helper.py console <socket> <log> <timeout> <wait-re> <command> <done-re>
#       Connect to a QEMU serial socket and copy everything to <log>.  Once
#       <wait-re> has been seen, activate the console (log in as root with
#       the kvm_x86_64 default password "onie" if asked) and type
#       <command>.  Exit 0 when <done-re> appears after that, 1 on timeout.

import http.server
import os
import re
import socket
import ssl
import struct
import sys
import threading
import time

NTP_EPOCH = 2208988800  # 1900-01-01 to 1970-01-01


def ntp_ts(t):
    return struct.pack("!II", int(t) + NTP_EPOCH, int((t % 1) * 2**32))


def sntp_server(port):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.bind(("127.0.0.1", port))
    while True:
        data, addr = s.recvfrom(512)
        if len(data) < 48:
            continue
        rx = time.time()
        vn = (data[0] >> 3) & 7
        reply = bytes([(0 << 6) | (vn << 3) | 4,   # LI 0, client's version, server
                       1,                          # stratum 1
                       data[2],                    # poll
                       0xEC])                      # precision 2^-20
        reply += struct.pack("!II", 0, 0x10)       # root delay, root dispersion
        reply += b"LOCL"
        reply += ntp_ts(rx)                        # reference
        reply += data[40:48]                       # originate = client transmit
        reply += ntp_ts(rx)                        # receive
        reply += ntp_ts(time.time())               # transmit
        s.sendto(reply, addr)


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, fmt, *args):
        sys.stderr.write("%s %s\n" % (self.server.server_port, fmt % args))


def serve(directory, http_port, sntp_port, tls):
    handler = lambda *a, **kw: Quiet(*a, directory=directory, **kw)
    servers = [http.server.ThreadingHTTPServer(("127.0.0.1", http_port), handler)]
    for spec in tls:
        port, files = spec.split("=", 1)
        cert, key = files.split(",", 1)
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", int(port)), handler)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(cert, key)
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
        servers.append(srv)
    for srv in servers:
        threading.Thread(target=srv.serve_forever, daemon=True).start()
    threading.Thread(target=sntp_server, args=(sntp_port,), daemon=True).start()
    sys.stderr.write("ready\n")
    sys.stderr.flush()
    while True:
        time.sleep(3600)


def console(sock_path, log_path, timeout, wait_re, command, done_re):
    deadline = time.time() + timeout
    s = None
    while s is None and time.time() < deadline:
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect(sock_path)
        except OSError:
            s = None
            time.sleep(0.2)
    if s is None:
        return 1
    s.settimeout(1)
    seen = ""
    state = "wait"
    sent_at = 0
    with open(log_path, "ab") as log:
        while time.time() < deadline:
            try:
                data = s.recv(4096)
                if not data:
                    break
            except socket.timeout:
                data = b""
            log.write(data)
            log.flush()
            seen += data.decode("utf-8", "replace")
            if state == "wait" and re.search(wait_re, seen):
                s.sendall(b"\r")
                state, seen = "activate", ""
                sent_at = time.time()
            elif state == "activate":
                if re.search(r"login: *$", seen):
                    s.sendall(b"root\r")
                    seen = ""
                elif re.search(r"[Pp]assword: *$", seen):
                    s.sendall(b"onie\r")
                    seen = ""
                elif re.search(r"[#$] *$", seen) or time.time() - sent_at > 20:
                    s.sendall(command.encode() + b"\r")
                    state, seen = "done", ""
                elif time.time() - sent_at > 3 and not seen:
                    s.sendall(b"\r")
                    sent_at = time.time()
            elif state == "done" and re.search(done_re, seen):
                return 0
            if len(seen) > 65536:
                seen = seen[-8192:]
    return 1


def main():
    if len(sys.argv) >= 5 and sys.argv[1] == "serve":
        serve(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]), sys.argv[5:])
    elif len(sys.argv) == 8 and sys.argv[1] == "console":
        sys.exit(console(sys.argv[2], sys.argv[3], int(sys.argv[4]),
                         sys.argv[5], sys.argv[6], sys.argv[7]))
    else:
        sys.stderr.write(__doc__ or "usage: see the header of this file\n")
        sys.exit(2)


if __name__ == "__main__":
    main()
