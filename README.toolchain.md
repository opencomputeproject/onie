# ONIE toolchains, build images and version pins

## Supported toolchains

ONIE builds its own cross toolchain with crosstool-NG (`make xtools`).
Which one is set by `GCC_VERSION`:

| GCC_VERSION | status | crosstool-NG | C library | build image |
|---|---|---|---|---|
| 14.4.0 | default | 1.29.0 | x86_64: uClibc-ng 1.0.60; armv8a: glibc 2.44 | Debian 13: `.github/onie-build/Dockerfile` (default) |
| 8.3.0 | legacy | 1.24.0 | x86_64: uClibc-ng 1.0.38 (1.0.35 where pinned); armv8a: glibc 2.29 | Debian 11: `.github/onie-build/Dockerfile`, `DEBIAN=11` |

Any other `GCC_VERSION` (for example 4.9.2 or 6.3.0) is no longer
supported and the build stops at once with a message naming the two
above.

The build image goes with the toolchain, not with the machine:

* GCC 14.4.0 needs the Debian 13 image.  Linux 6.x needs it as well: its
  objtool does not work with Debian 11's libelf.
* GCC 8.3.0 needs the Debian 11 image: crosstool-NG 1.24.0 and GCC 8.3.0
  do not build with a GCC 14 host compiler.  The build stops early if it
  finds one.

Both images come from one Dockerfile; its `DEBIAN` build argument picks
the release (13 by default):

    docker build -t onie-build-env .github/onie-build
    docker build -t onie-build-env-debian11 --build-arg DEBIAN=11 .github/onie-build

## Version pins

A machine's `machine.make` may set `GCC_VERSION`, and `LINUX_VERSION` /
`LINUX_MINOR_VERSION`.  Without them it builds with the default toolchain
and the default kernel (`LINUX_DEFAULT_VERSION` /
`LINUX_DEFAULT_MINOR_VERSION` in `build-config/make/kernel-download.make`).

**Pinning `GCC_VERSION` or `LINUX_VERSION` is not recommended without a
legitimate need**, such as kernel patches that have not been ported to the
default kernel yet.  A pinned toolchain or kernel misses the security and
bug fixes of the defaults, older kernel series are end-of-life upstream,
and the pinned combinations are not tested by ONIE's CI.

A build with the legacy toolchain or a pinned kernel prints a warning
banner at the start of the build, naming what is pinned, and again at
the end of `make all`.  It does not wait and is not stopped.

The build stops early, before anything is downloaded, only for
combinations that cannot work:

* a `GCC_VERSION` that is neither 14.4.0 nor 8.3.0;
* GCC 8.3.0 on a host with GCC 14 or newer (the Debian 13 image);
* GCC 8.3.0 with a package that needs GCC 14.4.0
  (`XTOOLS_DEFAULT_GCC_ONLY`).

## Moving a machine off a pin

1. Remove `GCC_VERSION` (and a `XTOOLS_LIBC_VERSION` that goes with it)
   from `machine.make` and build with the default toolchain in the
   Debian 13 image.  GCC 14 rejects some older C (implicit function
   declarations, implicit int, incompatible pointer types); vendor code
   that relies on it needs fixing in the machine's patches (as done for
   the celestica busybox and i2ctools patches).  ONIE does not build with
   `-fpermissive`.
2. Kernel pins: a kernel older than 6.x built with GCC 14 skips objtool
   and builds with `-Wno-error` (`KERNEL_OLD_GCC_COMPAT` in
   `build-config/make/kernel.make`).  Some old kernels (3.2 and 3.14 in
   particular) do not build with GCC 14 even so; the lasting fix is to
   port the machine's kernel patches to the default kernel and drop the
   pin.

## External toolchains

A machine built with `XTOOLS_ENABLE = no` uses its own compiler
(`CROSSBIN`, `TARGET`).  Its `GCC_VERSION` describes that compiler, so the
toolchain checks above do not apply to it; a pinned kernel still prints
the warning.
