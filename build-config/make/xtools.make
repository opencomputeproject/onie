#-------------------------------------------------------------------------------
#
#  Copyright (C) 2020 Alex Doyle <adoyle@nvidia.com>
#  Copyright (C) 2013,2014,2015,2017 Curt Brune <curt@cumulusnetworks.com>
#  Copyright (C) 2016 Pankaj Bansal <pankajbansal3073@gmail.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that defines the build of a particular
# toolchain using crosstool-NG.
#

# Note: To help debug problems with building a toolchain enable these
# options in $(XTOOLS_CONFIG)
#
#   CT_DEBUG_CT=y
#   CT_DEBUG_CT_SAVE_STEPS=y
#   CT_DEBUG_CT_SAVE_STEPS_GZIP=y
#

# The legacy toolchain keeps its original full .config files and naming.  Its
# kernel headers default to the machine's kernel; a machine can pin an older
# release that crosstool-NG 1.24 supports while building a newer kernel
# (headers are backwards compatible).
ifeq ($(XTOOLS_LEGACY),yes)
XTOOLS_CONFIG		?= conf/crosstool/gcc-$(GCC_VERSION)/$(XTOOLS_LIBC)-$(XTOOLS_LIBC_VERSION)/crosstool.$(ONIE_ARCH).config
XTOOLS_LINUX_VERSION		?= $(LINUX_VERSION)
XTOOLS_LINUX_MINOR_VERSION	?= $(LINUX_MINOR_VERSION)
XTOOLS_LINUX_RELEASE		= $(XTOOLS_LINUX_VERSION).$(XTOOLS_LINUX_MINOR_VERSION)
XTOOLS_LINUX_TARBALL	= linux-$(XTOOLS_LINUX_RELEASE).tar.xz
XTOOLS_LINUX_TARBALL_URLS = $(ONIE_MIRROR) \
	https://www.kernel.org/pub/linux/kernel/v$(firstword $(subst ., ,$(XTOOLS_LINUX_VERSION))).x
XTOOLS_HEADERS_VERSION	= $(XTOOLS_LINUX_RELEASE)
else
XTOOLS_CONFIG		?= conf/crosstool/gcc-$(GCC_VERSION)/$(XTOOLS_LIBC)-$(XTOOLS_LIBC_VERSION)/crosstool.$(ONIE_ARCH).defconfig
XTOOLS_HEADERS_VERSION	= $(XTOOLS_LINUX_VERSION)
endif

# Stop early when this GCC version has no crosstool-NG config for the
# machine's architecture.
ifndef MAKE_CLEAN
  ifeq ($(wildcard $(XTOOLS_CONFIG)),)
    $(error No GCC $(GCC_VERSION) toolchain config for ONIE_ARCH $(ONIE_ARCH) ($(XTOOLS_CONFIG) does not exist).  GCC $(GCC_VERSION) toolchains exist for: $(or $(sort $(patsubst crosstool.%,%,$(basename $(notdir $(wildcard conf/crosstool/gcc-$(GCC_VERSION)/*/crosstool.*config))))),none).  See README.toolchain.md)
  endif
endif
XTOOLS_ROOT		= $(BUILDDIR)/x-tools
XTOOLS_VERSION		= $(ONIE_ARCH)-g$(GCC_VERSION)-lnx$(XTOOLS_HEADERS_VERSION)-$(XTOOLS_LIBC)-$(XTOOLS_LIBC_VERSION)
XTOOLS_DIR		= $(XTOOLS_ROOT)/$(XTOOLS_VERSION)
XTOOLS_BUILD_DIR	= $(XTOOLS_DIR)/build
XTOOLS_INSTALL_DIR	= $(XTOOLS_DIR)/install
XTOOLS_DEBUG_ROOT	= $(XTOOLS_INSTALL_DIR)/$(TARGET)/$(TARGET)/debug-root
XTOOLS_STAMP_DIR	= $(XTOOLS_DIR)/stamp
XTOOLS_PREP_STAMP	= $(XTOOLS_STAMP_DIR)/xtools-prep
XTOOLS_DOWNLOAD_STAMP	= $(XTOOLS_STAMP_DIR)/xtools-download
XTOOLS_BUILD_STAMP	?= $(XTOOLS_STAMP_DIR)/xtools-build
XTOOLS_STAMP		= $(XTOOLS_PREP_STAMP) \
			  $(XTOOLS_DOWNLOAD_STAMP) \
			  $(XTOOLS_BUILD_STAMP) 

# The exported variables are used by the crosstool-NG configuration
# file.
export XTOOLS_INSTALL_DIR

PHONY += xtools xtools-prep xtools-download xtools-config \
	 xtools-build xtools-clean xtools-distclean uclibc-menuconfig

# List of common packages needed by crosstool-NG
CT_NG_COMPONENTS =	\
	autoconf-2.69.tar.xz		\
	automake-1.15.1.tar.xz		\
	duma_2_5_15.tar.gz		\
	gettext-0.19.8.1.tar.xz		\
	libelf-0.8.13.tar.gz		\
	libiconv-1.15.tar.gz		\
	libtool-2.4.6.tar.xz		\
	ltrace_0.7.3.orig.tar.bz2	\
	m4-1.4.18.tar.xz		\
	make-4.2.1.tar.bz2		\
	ncurses-6.0.tar.gz

ifeq ($(GCC_VERSION),8.3.0)
CT_NG_COMPONENTS +=	\
	binutils-2.32.tar.bz2 \
	expat-2.2.6.tar.bz2	    \
	gcc-8.3.0.tar.xz		\
	gdb-7.12.1.tar.xz       \
	gmp-6.1.2.tar.xz		\
	isl-0.20.tar.xz		\
	mpc-1.1.0.tar.gz        \
	mpfr-4.1.0.tar.xz		\
	strace-4.26.tar.xz      \
	zlib-1.2.11.tar.xz      
else ifeq ($(GCC_VERSION),14.4.0)
# crosstool-NG 1.29.0 fetches the rest of the GCC 14.4.0 toolchain component
# set itself, using its own pinned per-component checksums; the defconfig
# points it at mirrors.kernel.org/gnu before the GNU hosts.
#
# The GCC companion libraries are fetched here instead.  crosstool-NG stops
# the build at the first download whose digest does not match, without
# trying its other mirrors, so a single mirror that serves a bad copy fails
# the toolchain build.  fetch-package checks every download and moves on to
# the next URL.  crosstool-NG then takes these from CT_LOCAL_TARBALLS_DIR
# (DOWNLOADDIR) and does not download them.  Keep the versions in step with
# the CT_GMP_V_* / CT_MPFR_V_* / CT_MPC_V_* / CT_ISL_V_* choices in the
# defconfigs; the .sha512 pins match crosstool-NG's own chksum files.
CT_NG_COMPONENTS +=	\
	gmp-6.3.0.tar.xz		\
	isl-0.27.tar.xz			\
	mpc-1.3.1.tar.gz		\
	mpfr-4.2.2.tar.xz
else
  $(error CT_NG_COMPONENTS download: Unsupported GCC version: $(GCC_VERSION))
endif

ifeq ($(XTOOLS_LIBC),glibc)
# https://ftp.gnu.org/gnu/glibc/glibc-2.34.tar.xz
  CT_NG_COMPONENTS += glibc-$(XTOOLS_LIBC_VERSION).tar.xz
endif

# Upstream locations for the crosstool-NG components, tried in order
# after $(CROSSTOOL_ONIE_MIRROR) so a toolchain can still be built when
# the ONIE mirror is unavailable.  Every tarball is still verified
# against its SHA512 in $(UPSTREAMDIR).  mirrors.kernel.org comes first, as
# in the crosstool-NG defconfigs: ftp.gnu.org has had outages where its
# connections time out.
CT_NG_GNU_MIRRORS = http://mirrors.kernel.org/gnu http://ftp.gnu.org/gnu

# Packages found at $(CT_NG_GNU_MIRRORS)/<package>
CT_NG_GNU_PKGS = autoconf automake binutils gdb gettext glibc gmp libiconv \
		 libtool m4 make mpc mpfr ncurses

# Helpers that split a tarball name such as gcc-8.3.0.tar.xz:
#   ct_ng_stem -> gcc-8.3.0
#   ct_ng_name -> gcc
#   ct_ng_ver  -> 8.3.0
ct_ng_stem = $(basename $(basename $(1)))
ct_ng_name = $(firstword $(subst _, ,$(subst -, ,$(1))))
ct_ng_ver  = $(patsubst $(call ct_ng_name,$(1))-%,%,$(call ct_ng_stem,$(1)))

CT_NG_URLS_gcc    = $(addsuffix /gcc/$(call ct_ng_stem,$(1)),$(CT_NG_GNU_MIRRORS))
CT_NG_URLS_duma   = http://downloads.sourceforge.net/project/duma/duma/$(subst _,.,$(patsubst duma_%,%,$(call ct_ng_stem,$(1))))
CT_NG_URLS_expat  = http://github.com/libexpat/libexpat/releases/download/R_$(subst .,_,$(call ct_ng_ver,$(1)))
CT_NG_URLS_isl    = http://libisl.sourceforge.io
CT_NG_URLS_libelf = http://fossies.org/linux/misc/old
CT_NG_URLS_ltrace = http://deb.debian.org/debian/pool/main/l/ltrace
CT_NG_URLS_strace = http://strace.io/files/$(call ct_ng_ver,$(1))
CT_NG_URLS_zlib   = http://downloads.sourceforge.net/project/libpng/zlib/$(call ct_ng_ver,$(1))

# $(call ct_ng_urls,tarball) -> upstream URL list for that tarball
ct_ng_urls = $(if $(filter $(call ct_ng_name,$(1)),$(CT_NG_GNU_PKGS)),\
		$(addsuffix /$(call ct_ng_name,$(1)),$(CT_NG_GNU_MIRRORS)),\
		$(call CT_NG_URLS_$(call ct_ng_name,$(1)),$(1)))

xtools: $(XTOOLS_STAMP)

xtools-prep: $(XTOOLS_PREP_STAMP)
$(XTOOLS_PREP_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Preparing xtools for $(XTOOLS_VERSION) ===="
	$(Q) mkdir -p $(XTOOLS_BUILD_DIR) $(XTOOLS_INSTALL_DIR) $(XTOOLS_STAMP_DIR)
	$(Q) touch $@

DOWNLOAD += $(XTOOLS_DOWNLOAD_STAMP)
xtools-download: $(XTOOLS_DOWNLOAD_STAMP)
$(XTOOLS_DOWNLOAD_STAMP): $(XTOOLS_PREP_STAMP) | $(KERNEL_DOWNLOAD_STAMP) $(UCLIBC_DOWNLOAD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting upstream crosstool-NG component libraries ===="
	$(Q) [ "$(XTOOLS_LEGACY)" != yes ] || [ "$(XTOOLS_LINUX_RELEASE)" = "$(LINUX_RELEASE)" ] || \
		$(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(XTOOLS_LINUX_TARBALL) $(XTOOLS_LINUX_TARBALL_URLS)
	$(Q) $(foreach F,$(CT_NG_COMPONENTS),echo "==== Getting upstream $(F) ====" && \
		$(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(F) $(CROSSTOOL_ONIE_MIRROR) $(call ct_ng_urls,$(F)) && ) true
	$(Q) touch $@

ifeq ($(XTOOLS_LEGACY),yes)
#
# Legacy toolchain: set CT_LINUX_VERSION and CT_LINUX_V_a_b=y in the copied
# config, as before the toolchain move.
#
CT_LINUX_V = $(subst .,_,$(XTOOLS_LINUX_VERSION))
$(XTOOLS_BUILD_DIR)/.config: $(XTOOLS_CONFIG) $(XTOOLS_PREP_STAMP)
	$(Q) echo "==== Copying $(XTOOLS_CONFIG) to $@ ===="
	$(Q) cp -v $< $(XTOOLS_BUILD_DIR)/.config
	$(Q) echo "==== Setting kernel version to $(XTOOLS_LINUX_RELEASE) in .config ===="
	$(Q) sed -i 's/CT_LINUX_VERSION=.*"/CT_LINUX_VERSION="$(XTOOLS_LINUX_RELEASE)"/g' $(XTOOLS_BUILD_DIR)/.config
	$(Q) sed -i 's/CT_LINUX_V_$(CT_LINUX_V) is not set/CT_LINUX_V_$(CT_LINUX_V)=y/g' $(XTOOLS_BUILD_DIR)/.config
else
#
# Select the toolchain kernel-headers series (CT_LINUX_V_a_b=y) before
# expanding the defconfig, so kconfig resolves CT_LINUX_VERSION to the point
# release crosstool-NG pins (and verifies) for that series, together with
# every option derived from it.  Patching CT_LINUX_VERSION into the expanded
# .config instead leaves crosstool-NG's newest kernel selected underneath and
# names a version crosstool-NG holds no digest for.
#
CT_LINUX_V = $(subst .,_,$(XTOOLS_LINUX_VERSION))
$(XTOOLS_BUILD_DIR)/.config: $(XTOOLS_CONFIG) $(XTOOLS_PREP_STAMP) $(CROSSTOOL_NG_BUILD_STAMP)
	$(Q) echo "==== Expanding $(XTOOLS_CONFIG) into $@ via ct-ng defconfig (kernel headers $(XTOOLS_LINUX_VERSION)) ===="
	$(Q) { cat $(XTOOLS_CONFIG) && echo "CT_LINUX_V_$(CT_LINUX_V)=y" ; } > $(XTOOLS_BUILD_DIR)/defconfig
	$(Q) cd $(XTOOLS_BUILD_DIR) && DEFCONFIG=defconfig $(CROSSTOOL_NG_DIR)/ct-ng defconfig
	$(Q) grep -q '^CT_LINUX_V_$(CT_LINUX_V)=y' $@ || \
		{ echo "ERROR: crosstool-NG $(CROSSTOOL_NG_VERSION) has no kernel-headers series $(XTOOLS_LINUX_VERSION)" ; rm -f $@ ; false ; }

endif

xtools-config: $(XTOOLS_BUILD_DIR)/.config $(CROSSTOOL_NG_BUILD_STAMP)
	$(Q) cd $(XTOOLS_BUILD_DIR) && $(CROSSTOOL_NG_DIR)/ct-ng menuconfig

xtools-old-config: $(XTOOLS_BUILD_DIR)/.config $(CROSSTOOL_NG_BUILD_STAMP)
	$(Q) cd $(XTOOLS_BUILD_DIR) && $(CROSSTOOL_NG_DIR)/ct-ng oldconfig

xtools-download-only: $(XTOOLS_BUILD_DIR)/.config $(CROSSTOOL_NG_BUILD_STAMP)
	$(Q) cd $(XTOOLS_BUILD_DIR) && $(CROSSTOOL_NG_DIR)/ct-ng build STOP=libc_check_config

xtools-build: $(XTOOLS_BUILD_STAMP)
$(XTOOLS_BUILD_STAMP): $(XTOOLS_BUILD_DIR)/.config $(XTOOLS_DOWNLOAD_STAMP) $(CROSSTOOL_NG_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Building xtools for $(XTOOLS_VERSION) in $(XTOOLS_BUILD_DIR) ===="
	$(Q) cd $(XTOOLS_BUILD_DIR) && \
		$(CROSSTOOL_NG_DIR)/ct-ng build || (rm $(XTOOLS_BUILD_DIR)/.config.2 && false)
	$(Q) touch $@

xtools-clean:
	$(Q) if [ -d $(XTOOLS_DIR) ] ; then \
		echo -n "=== Cleaning $(XTOOLS_VERSION) ..." ; \
		chmod +w -R $(XTOOLS_DIR) ; \
		rm -rf $(XTOOLS_DIR) ; \
		echo " done ===" ; \
	fi
	$(Q) echo "=== Finished making $@ ==="

DIST_CLEAN += xtools-distclean
xtools-distclean:
	$(Q) ( [ -d $(XTOOLS_ROOT) ] && chmod +w -R $(XTOOLS_ROOT) ) || true
	$(Q) for d in $(XTOOLS_ROOT)/* ; do \
		[ -e "$$d" ] || break ; \
		echo -n "=== Cleaning $$(basename $$d) ... " ; \
		rm -rf $$d ; \
		echo " done ===" ; done
	$(Q) rm -rf $(XTOOLS_ROOT)
	$(Q) echo "=== Finished making $@ ==="


# The config for uclibc is passed in for build.
# However, if the uclibc configuration options are needed for
#  upgrade or debug, the menuconfig can be run here.
#  The new .config will need to be merged (or upgraded) 
#  with the existing one to actually be applied, though.
uclibc-menuconfig:
# The rest of the path can be hardcodeed since only x86 uses uClibc
	$(Q)  cd  $(XTOOLS_BUILD_DIR)/build/x86_64-onie-linux-uclibc/src/uClibc \
			&& make menuconfig
	$(Q)  echo "=== uClibc config file is here: ==="
	$(Q)  echo "$(XTOOLS_BUILD_DIR)/build/x86_64-onie-linux-uclibc/src/uClibc"
	$(Q)  ls -al $(XTOOLS_BUILD_DIR)/build/x86_64-onie-linux-uclibc/src/uClibc

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
