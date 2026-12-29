#-------------------------------------------------------------------------------
#
#  Copyright (C) 2020 Alex Doyle <adoyle@nvidia.com>
#  Copyright (C) 2013,2014,2017 Curt Brune <curt@cumulusnetworks.com>
#  Copyright (C) 2016 Pankaj Bansal <pankajbansal3073@gmail.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that defines the build of crosstool-NG
#

# Default GCC version to build for the toolchain.
#  Tip: Reference a Debian install for related component versions.
#  To upgrade the sha512 pin for a new package:
#     sha512sum ./gcc-8.3.0.tar.xz > ./upstream/gcc-8.3.0.tar.xz.sha512
#     https://ftp.gnu.org/pub/gnu/gcc/gcc-8.3.0/gcc-8.3.0.tar.xz
#
# Toolchains this tree builds (see README.toolchain.md):
#   14.4.0  the default: crosstool-NG 1.29.0, Debian 13 build image
#   8.3.0   legacy, for machines that still pin it: crosstool-NG 1.24.0,
#           its original configs, Debian 11 build image
#           (.github/onie-build/Dockerfile with DEBIAN=11)
XTOOLS_DEFAULT_GCC_VERSION	= 14.4.0
XTOOLS_LEGACY_GCC_VERSIONS	= 8.3.0
GCC_VERSION 			?= $(XTOOLS_DEFAULT_GCC_VERSION)

ifneq ($(filter $(GCC_VERSION),$(XTOOLS_LEGACY_GCC_VERSIONS)),)
  XTOOLS_LEGACY = yes
else
  XTOOLS_LEGACY = no
endif

# Stop before anything is fetched or built for a toolchain that cannot be
# built here.  (A "clean" goal still runs.)
ifndef MAKE_CLEAN
  ifeq ($(filter $(GCC_VERSION),$(XTOOLS_DEFAULT_GCC_VERSION) $(XTOOLS_LEGACY_GCC_VERSIONS)),)
    $(error GCC $(GCC_VERSION) is no longer supported; use $(XTOOLS_DEFAULT_GCC_VERSION) (default) or $(XTOOLS_LEGACY_GCC_VERSIONS) (legacy) and drop or update the GCC_VERSION pin.  See README.toolchain.md)
  endif
  # crosstool-NG 1.24.0 and GCC 8.3.0 do not build with a GCC 14 host
  # compiler (the Debian 13 build image).
  ifeq ($(XTOOLS_LEGACY),yes)
    XTOOLS_HOST_GCC_MAJOR := $(firstword $(subst ., ,$(shell gcc -dumpversion 2>/dev/null)))
    ifeq ($(shell test "0$(XTOOLS_HOST_GCC_MAJOR)" -ge 14 && echo too-new),too-new)
      $(error GCC $(GCC_VERSION) is a legacy toolchain and does not build on this host (host GCC $(XTOOLS_HOST_GCC_MAJOR), as in the Debian 13 build image); build in the Debian 11 image (.github/onie-build/Dockerfile built with --build-arg DEBIAN=11).  See README.toolchain.md)
    endif
  endif
endif

# https://uclibc-ng.org/
XTOOLS_LIBC 			?= uClibc-ng
ifeq ($(XTOOLS_LEGACY),yes)
  XTOOLS_LIBC_VERSION 		?= 1.0.38
else
  XTOOLS_LIBC_VERSION 		?= 1.0.60
endif

# Kernel-headers version the cross toolchain (uClibc) is built against.
# Deliberately decoupled from LINUX_VERSION (the image kernel): a libc
# built against an older-but-recent header set runs fine on a newer
# kernel, so the image kernel can advance without rebuilding the cross
# toolchain.  This is a crosstool-NG kernel series (major.minor, the
# CT_LINUX_V_<major>_<minor> choice); crosstool-NG picks and verifies the
# point release (6.16.9 in crosstool-NG 1.29.0).  The legacy toolchain
# is built against the image kernel's headers, as before (see xtools.make).
ifneq ($(XTOOLS_LEGACY),yes)
  XTOOLS_LINUX_VERSION 		?= 6.16
endif

# http://crosstool-ng.github.io/
CROSSTOOL_NG_DESC		= crosstool-NG
ifeq ($(XTOOLS_LEGACY),yes)
  CROSSTOOL_NG_VERSION		= 1.24.0
  CROSSTOOL_NG_URLS		+= $(ONIE_MIRROR) http://crosstool-ng.org/download/crosstool-ng \
				   https://github.com/crosstool-ng/crosstool-ng/releases/download/crosstool-ng-$(CROSSTOOL_NG_VERSION)
  CROSSTOOL_NG_SERIES		= series-1.24.0
else
  CROSSTOOL_NG_VERSION		= 1.29.0
  CROSSTOOL_NG_URLS		+= $(ONIE_MIRROR) https://github.com/crosstool-ng/crosstool-ng/releases/download/crosstool-ng-$(CROSSTOOL_NG_VERSION)
  CROSSTOOL_NG_SERIES		= series
endif
CROSSTOOL_NG_TARBALL		= crosstool-ng-$(CROSSTOOL_NG_VERSION).tar.xz
CROSSTOOL_NG_BUILD_DIR		= $(BUILDDIR)/crosstool-ng
# The legacy crosstool-NG keeps its stamps apart, so one tree can build both.
CROSSTOOL_NG_STAMP_DIR		= $(CROSSTOOL_NG_BUILD_DIR)/stamp$(if $(filter yes,$(XTOOLS_LEGACY)),-$(CROSSTOOL_NG_VERSION))
CROSSTOOL_NG_DIR		= $(CROSSTOOL_NG_BUILD_DIR)/crosstool-ng-$(CROSSTOOL_NG_VERSION)

CROSSTOOL_NG_SRCPATCHDIR	= $(PATCHDIR)/crosstool-NG
CROSSTOOL_NG_LOCAL_PATCHDIR	= $(CROSSTOOL_NG_SRCPATCHDIR)/local
CROSSTOOL_NG_DOWNLOAD_STAMP	= $(DOWNLOADDIR)/crosstool-ng-$(CROSSTOOL_NG_VERSION)-download
CROSSTOOL_NG_SOURCE_STAMP	= $(CROSSTOOL_NG_STAMP_DIR)/crosstool-ng-source
CROSSTOOL_NG_PATCH_STAMP	= $(CROSSTOOL_NG_STAMP_DIR)/crosstool-ng-patch
CROSSTOOL_NG_CONFIGURE_STAMP	= $(CROSSTOOL_NG_STAMP_DIR)/crosstool-ng-configure
CROSSTOOL_NG_BUILD_STAMP	= $(CROSSTOOL_NG_STAMP_DIR)/crosstool-ng-build
CROSSTOOL_NG_STAMP		= $(CROSSTOOL_NG_SOURCE_STAMP) \
				  $(CROSSTOOL_NG_PATCH_STAMP) \
				  $(CROSSTOOL_NG_CONFIGURE_STAMP) \
				  $(CROSSTOOL_NG_BUILD_STAMP) 

# Setup a mirror to use for packages needed by crosstool-NG
CROSSTOOL_ONIE_MIRROR  ?= $(ONIE_MIRROR)/crosstool-NG
export CROSSTOOL_ONIE_MIRROR
export XTOOLS_LIBC_VERSION
export XTOOLS_LIBC
export GCC_VERSION
export CROSSTOOL_NG_LOCAL_PATCHDIR

PHONY += crosstool-ng crosstool-ng-download crosstool-ng-source crosstool-ng-patch \
	 crosstool-ng-configure crosstool-ng-build crosstool-ng-clean \
	 crosstool-ng-download-clean crosstool-ng-menuconfig

crosstool-ng: $(CROSSTOOL_NG_STAMP)

DOWNLOAD += $(CROSSTOOL_NG_DOWNLOAD_STAMP)
crosstool-ng-download: $(CROSSTOOL_NG_DOWNLOAD_STAMP)
$(CROSSTOOL_NG_DOWNLOAD_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting upstream $(CROSSTOOL_NG_DESC) ===="
	$(Q) $(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(CROSSTOOL_NG_TARBALL) $(CROSSTOOL_NG_URLS)
	$(Q) touch $@

SOURCE += $(CROSSTOOL_NG_SOURCE_STAMP)
crosstool-ng-source: $(CROSSTOOL_NG_SOURCE_STAMP)
$(CROSSTOOL_NG_SOURCE_STAMP): $(CROSSTOOL_NG_DOWNLOAD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Extracting upstream $(CROSSTOOL_NG_DESC) ===="
	$(Q) $(SCRIPTDIR)/extract-package $(CROSSTOOL_NG_BUILD_DIR) $(DOWNLOADDIR)/$(CROSSTOOL_NG_TARBALL)
	$(Q) if [ -d "$(CROSSTOOL_NG_BUILD_DIR)/crosstool-ng-crosstool-ng-$(CROSSTOOL_NG_VERSION)" ] ; then \
		mv "$(CROSSTOOL_NG_BUILD_DIR)/crosstool-ng-crosstool-ng-$(CROSSTOOL_NG_VERSION)" $(CROSSTOOL_NG_DIR) ; \
	fi
	$(Q) mkdir -p $(CROSSTOOL_NG_STAMP_DIR)
	$(Q) touch $@

crosstool-ng-patch: $(CROSSTOOL_NG_PATCH_STAMP)
$(CROSSTOOL_NG_PATCH_STAMP): $(CROSSTOOL_NG_SOURCE_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Patching Crosstool_Ng ===="
	$(Q) if test -s $(CROSSTOOL_NG_SRCPATCHDIR)/$(CROSSTOOL_NG_SERIES); then \
		$(SCRIPTDIR)/apply-patch-series $(CROSSTOOL_NG_SRCPATCHDIR)/$(CROSSTOOL_NG_SERIES) $(CROSSTOOL_NG_DIR); \
	     fi
	$(Q) touch $@

crosstool-ng-configure: $(CROSSTOOL_NG_CONFIGURE_STAMP)
$(CROSSTOOL_NG_CONFIGURE_STAMP): $(CROSSTOOL_NG_PATCH_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Configuring $(CROSSTOOL_NG_DESC) ===="
	$(Q) cd $(CROSSTOOL_NG_DIR) && \
		./bootstrap && \
		./configure --enable-local
	$(Q) touch $@

crosstool-ng-build: $(CROSSTOOL_NG_BUILD_STAMP)
$(CROSSTOOL_NG_BUILD_STAMP): $(CROSSTOOL_NG_CONFIGURE_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Building crosstool-ng-$(CROSSTOOL_NG_VERSION) ===="
	$(Q) $(MAKE) -C $(CROSSTOOL_NG_DIR) MAKELEVEL=0
	$(Q) touch $@

# To explore crosstool-ng options
crosstool-ng-menuconfig:
	$(Q) $(CROSSTOOL_NG_DIR)/ct-ng menuconfig


DIST_CLEAN += crosstool-ng-clean
crosstool-ng-clean:
	$(Q) rm -rf $(CROSSTOOL_NG_BUILD_DIR)
	$(Q) rm -f $(CROSSTOOL_NG_STAMP)
	$(Q) echo "=== Finished making $@ ==="

DOWNLOAD_CLEAN += crosstool-ng-download-clean
crosstool-ng-download-clean:
	$(Q) rm -f $(CROSSTOOL_NG_DOWNLOAD_STAMP) $(DOWNLOADDIR)/$(CROSSTOOL_NG_TARBALL)

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
