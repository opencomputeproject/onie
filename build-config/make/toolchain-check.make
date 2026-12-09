#-------------------------------------------------------------------------------
#
#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# Toolchain and kernel version checks (see README.toolchain.md).
#
# A legacy toolchain (GCC_VERSION = 8.3.0) or a pinned kernel (a
# LINUX_VERSION / LINUX_MINOR_VERSION other than the default) still builds,
# but prints a warning banner at the start of the build and again at the
# end of "make all".  Nothing here stops a build that can work;
# crosstool-ng.make stops the ones that cannot.
#

# Packages that build only with the default toolchain add their name here.
XTOOLS_DEFAULT_GCC_ONLY ?=

ONIE_PIN_NOTES =
ifeq ($(XTOOLS_ENABLE),yes)
  ifeq ($(XTOOLS_LEGACY),yes)
    ifndef MAKE_CLEAN
      ifneq ($(strip $(XTOOLS_DEFAULT_GCC_ONLY)),)
        $(error $(strip $(XTOOLS_DEFAULT_GCC_ONLY)) needs GCC $(XTOOLS_DEFAULT_GCC_VERSION); drop the GCC_VERSION = $(GCC_VERSION) pin.  See README.toolchain.md)
      endif
    endif
    ONIE_PIN_NOTES += "GCC $(GCC_VERSION) is a legacy toolchain (default: GCC $(XTOOLS_DEFAULT_GCC_VERSION)), built with crosstool-NG $(CROSSTOOL_NG_VERSION) in the Debian 11 build image."
  endif
endif
ifneq ($(LINUX_RELEASE),$(LINUX_DEFAULT_VERSION).$(LINUX_DEFAULT_MINOR_VERSION))
  ONIE_PIN_NOTES += "The kernel is pinned to Linux $(LINUX_RELEASE) (default: $(LINUX_DEFAULT_VERSION).$(LINUX_DEFAULT_MINOR_VERSION)).  Older kernel series are end-of-life upstream."
endif

ONIE_PIN_GOALS = $(filter-out help onie-release-tag %build-host %clean,$(MAKECMDGOALS))

ifneq ($(strip $(ONIE_PIN_NOTES)),)
  # At the start: once, from the top-level make only.
  ifeq ($(MAKELEVEL),0)
    ifneq ($(ONIE_PIN_GOALS),)
      ONIE_PIN_WARNING_START := $(shell $(SCRIPTDIR)/onie-pin-warning $(ONIE_PIN_NOTES) >&2)
    endif
  endif
  # At the end of "make all" (see the "all" recipe).
  ONIE_PIN_WARNING_END = $(SCRIPTDIR)/onie-pin-warning $(ONIE_PIN_NOTES)
else
  ONIE_PIN_WARNING_END = true
endif
