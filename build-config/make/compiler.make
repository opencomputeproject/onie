#-------------------------------------------------------------------------------
#
#  Copyright (C) 2013,2014,2015 Curt Brune <curt@cumulusnetworks.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that defines compiler and linker options
# for building the user space tools.
#
# Note: The kernel and u-boot do not use these options.
#

# glibc 2.43 and later make strchr(), strrchr(), bsearch() and friends
# return a const pointer when passed one (ISO C23).  Older code that
# assigns the result to a plain pointer then warns with
# -Wdiscarded-qualifiers, which fails a package that builds with -Werror.
# ONIE_GLIBC_COMPAT_CFLAGS keeps that a warning; only the packages that
# need it add it to their flags (efivar, grub), so the warning
# stays fatal everywhere else.
ifeq ($(XTOOLS_LIBC),glibc)
  ifeq ($(shell printf '%s\n' 2.43 "$(XTOOLS_LIBC_VERSION)" | sort -V | head -n1),2.43)
    ONIE_GLIBC_COMPAT_CFLAGS = -Wno-error=discarded-qualifiers
  endif
endif

export ONIE_CPPFLAGS	= --sysroot=$(DEV_SYSROOT)
export ONIE_CFLAGS	= -Os $(ONIE_CPPFLAGS)
export ONIE_CXXFLAGS	= -Os $(ONIE_CPPFLAGS)
export ONIE_LDFLAGS	= --sysroot=$(DEV_SYSROOT)

export ONIE_PKG_CONFIG	= \
	PKG_CONFIG_SYSROOT_DIR=$(DEV_SYSROOT) \
	PKG_CONFIG_LIBDIR=$(DEV_SYSROOT)/usr/lib/pkgconfig

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
