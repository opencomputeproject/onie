#-------------------------------------------------------------------------------
#
#  Copyright (C) 2013,2014,2017 Curt Brune <curt@cumulusnetworks.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that defines the build of some libraries
# from the util-linux package.
#
UTILLINUX_MAJOR_VERSION = 2.42
UTILLINUX_VERSION		= $(UTILLINUX_MAJOR_VERSION).4
UTILLINUX_TARBALL		= util-linux-$(UTILLINUX_VERSION).tar.xz
UTILLINUX_TARBALL_URLS		+= $(ONIE_MIRROR) \
					https://www.kernel.org/pub/linux/utils/util-linux/v$(UTILLINUX_MAJOR_VERSION)

ifneq ($(filter yes, $(EXT3_4_ENABLE) $(LVM2_ENABLE)),)
  UTILLINUX_FLAVOR	= util-linux
else
  # some legacy machine do not enable ext3/4 or lvm2 due to storage space concerns
  UTILLINUX_FLAVOR	= util-linux-no-ext3-4
endif

UTILLINUX_BUILD_DIR		= $(USER_BUILDDIR)/$(UTILLINUX_FLAVOR)
UTILLINUX_DIR			= $(UTILLINUX_BUILD_DIR)/util-linux-$(UTILLINUX_VERSION)

UTILLINUX_DOWNLOAD_STAMP	= $(DOWNLOADDIR)/$(UTILLINUX_FLAVOR)-download
UTILLINUX_SOURCE_STAMP		= $(USER_STAMPDIR)/$(UTILLINUX_FLAVOR)-source
UTILLINUX_CONFIGURE_STAMP	= $(USER_STAMPDIR)/$(UTILLINUX_FLAVOR)-configure
UTILLINUX_BUILD_STAMP		= $(USER_STAMPDIR)/$(UTILLINUX_FLAVOR)-build
UTILLINUX_INSTALL_STAMP		= $(STAMPDIR)/$(UTILLINUX_FLAVOR)-install
UTILLINUX_STAMP			= $(UTILLINUX_SOURCE_STAMP) \
					$(UTILLINUX_CONFIGURE_STAMP) \
					$(UTILLINUX_BUILD_STAMP) \
					$(UTILLINUX_INSTALL_STAMP)

PHONY += util-linux util-linux-download util-linux-source util-linux-configure \
	util-linux-build util-linux-install util-linux-clean util-linux-download-clean \
	util-linux-configure-help 

UTILLINUX_CONFIG	= --enable-libuuid
UTILLINUX_LIBS		= \
	libuuid.so.1    libuuid.so.1.3.0
UTILLINUX_USR_LIBS	= \
	libuuid.so

ifeq ($(UTILLINUX_FLAVOR),util-linux)
# These are needed when ext34 and lvm2 are enabled
UTILLINUX_CONFIG	+= --enable-libblkid
UTILLINUX_LIBS		+= \
	libblkid.so.1   libblkid.so.1.1.0
UTILLINUX_USR_LIBS	+= \
	libblkid.so
endif

util-linux: $(UTILLINUX_STAMP)

DOWNLOAD += $(UTILLINUX_DOWNLOAD_STAMP)
util-linux-download: $(UTILLINUX_DOWNLOAD_STAMP)
$(UTILLINUX_DOWNLOAD_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting upstream util-linux ===="
	$(Q) $(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(UTILLINUX_TARBALL) $(UTILLINUX_TARBALL_URLS)
	$(Q) touch $@

SOURCE += $(UTILLINUX_SOURCE_STAMP)
util-linux-source: $(UTILLINUX_SOURCE_STAMP)
$(UTILLINUX_SOURCE_STAMP): $(USER_TREE_STAMP) | $(UTILLINUX_DOWNLOAD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Extracting upstream util-linux ===="
	$(Q) $(SCRIPTDIR)/extract-package $(UTILLINUX_BUILD_DIR) $(DOWNLOADDIR)/$(UTILLINUX_TARBALL)
	$(Q) touch $@

ifndef MAKE_CLEAN
UTILLINUX_NEW_FILES = $(shell test -d $(UTILLINUX_DIR) && test -f $(UTILLINUX_BUILD_STAMP) && \
	              find -L $(UTILLINUX_DIR) -newer $(UTILLINUX_BUILD_STAMP) -type f \
			\! -name libblkid.so.1.1.0T -print -quit)
endif

util-linux-configure-help: $(UTILLINUX_SOURCE_STAMP) | $(DEV_SYSROOT_INIT_STAMP)
	$(Q) echo "====  Configure help for util-linux-$(UTILLINUX_VERSION) ===="
	$(Q) cd $(UTILLINUX_DIR) && PATH='$(CROSSBIN):$(PATH)'	\
		$(UTILLINUX_DIR)/configure --help

# util-linux 2.42 uses C11 static_assert, which the <assert.h> of
# uClibc-ng 1.0.38 (legacy GCC 8.3.0 toolchain) does not define.
UTILLINUX_CFLAGS = $(ONIE_CFLAGS)
ifeq ($(XTOOLS_LEGACY),yes)
  UTILLINUX_CFLAGS += -Dstatic_assert=_Static_assert
endif

util-linux-configure: $(UTILLINUX_CONFIGURE_STAMP)
$(UTILLINUX_CONFIGURE_STAMP): $(UTILLINUX_SOURCE_STAMP) | $(DEV_SYSROOT_INIT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Configure util-linux-$(UTILLINUX_VERSION) ===="
	$(Q) cd $(UTILLINUX_DIR) && PATH='$(CROSSBIN):$(PATH)'	\
		$(UTILLINUX_DIR)/configure			\
		--enable-shared					\
		--prefix=/usr					\
		--build=$(BUILD_TRIPLET)			\
		--host=$(TARGET)				\
		CC=$(CROSSPREFIX)gcc				\
		CFLAGS="$(UTILLINUX_CFLAGS)"			\
		--disable-tls					\
		--disable-all-programs				\
		--without-python				\
		$(UTILLINUX_CONFIG)				\
		$(ONIE_PKG_CONFIG)
	$(Q) touch $@

util-linux-build: $(UTILLINUX_BUILD_STAMP)
$(UTILLINUX_BUILD_STAMP): $(UTILLINUX_CONFIGURE_STAMP) $(UTILLINUX_NEW_FILES)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Building util-linux-$(UTILLINUX_VERSION) ===="
	$(Q) PATH='$(CROSSBIN):$(PATH)'	$(MAKE) -C $(UTILLINUX_DIR) DESTDIR=$(DEV_SYSROOT) 
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(UTILLINUX_DIR) DESTDIR=$(DEV_SYSROOT) install
	$(Q) touch $@

util-linux-install: $(UTILLINUX_INSTALL_STAMP)
$(UTILLINUX_INSTALL_STAMP): $(SYSROOT_INIT_STAMP) $(UTILLINUX_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Installing util-linux in $(SYSROOTDIR) ===="
	$(Q) for file in $(UTILLINUX_LIBS) ; do \
		cp -av $(DEV_SYSROOT)/lib/$$file $(SYSROOTDIR)/lib/ || exit 1 ; \
	     done
	$(Q) for file in $(UTILLINUX_USR_LIBS) ; do \
		cp -av $(DEV_SYSROOT)/usr/lib/$$file $(SYSROOTDIR)/usr/lib/ || exit 1 ; \
	     done
	$(Q) touch $@

USER_CLEAN += util-linux-clean
util-linux-clean:
	$(Q) rm -rf $(UTILLINUX_BUILD_DIR)
	$(Q) rm -f $(UTILLINUX_STAMP)
	$(Q) echo "=== Finished making $@ for $(PLATFORM)"

DOWNLOAD_CLEAN += util-linux-download-clean
util-linux-download-clean:
	$(Q) rm -f $(UTILLINUX_DOWNLOAD_STAMP) $(DOWNLOADDIR)/$(UTILLINUX_TARBALL)

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
