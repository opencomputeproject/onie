#-------------------------------------------------------------------------------
#
#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that defines the build of libxcrypt
#
# glibc 2.39 and later no longer ship libcrypt (crypt(), <crypt.h>), which
# busybox's password applets and dropbear's password authentication need.
# libxcrypt is the replacement distributions use.  Built only for glibc
# toolchains that lack libcrypt (see LIBXCRYPT_ENABLE in the Makefile).
#

LIBXCRYPT_VERSION	= 4.5.2
LIBXCRYPT_TARBALL	= libxcrypt-$(LIBXCRYPT_VERSION).tar.xz
LIBXCRYPT_TARBALL_URLS	+= $(ONIE_MIRROR) \
			   https://github.com/besser82/libxcrypt/releases/download/v$(LIBXCRYPT_VERSION)
LIBXCRYPT_BUILD_DIR	= $(USER_BUILDDIR)/libxcrypt
LIBXCRYPT_DIR		= $(LIBXCRYPT_BUILD_DIR)/libxcrypt-$(LIBXCRYPT_VERSION)

LIBXCRYPT_DOWNLOAD_STAMP	= $(DOWNLOADDIR)/libxcrypt-$(LIBXCRYPT_VERSION)-download
LIBXCRYPT_SOURCE_STAMP		= $(USER_STAMPDIR)/libxcrypt-source
LIBXCRYPT_CONFIGURE_STAMP	= $(USER_STAMPDIR)/libxcrypt-configure
LIBXCRYPT_BUILD_STAMP		= $(USER_STAMPDIR)/libxcrypt-build
LIBXCRYPT_INSTALL_STAMP		= $(STAMPDIR)/libxcrypt-install
LIBXCRYPT_STAMP			= $(LIBXCRYPT_SOURCE_STAMP) \
				  $(LIBXCRYPT_CONFIGURE_STAMP) \
				  $(LIBXCRYPT_BUILD_STAMP) \
				  $(LIBXCRYPT_INSTALL_STAMP)

PHONY += libxcrypt libxcrypt-download libxcrypt-source libxcrypt-configure \
	 libxcrypt-build libxcrypt-install libxcrypt-clean \
	 libxcrypt-download-clean

LIBXCRYPT_LIBS = libcrypt.so.2 libcrypt.so.2.0.0

libxcrypt: $(LIBXCRYPT_STAMP)

DOWNLOAD += $(LIBXCRYPT_DOWNLOAD_STAMP)
libxcrypt-download: $(LIBXCRYPT_DOWNLOAD_STAMP)
$(LIBXCRYPT_DOWNLOAD_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting upstream libxcrypt ===="
	$(Q) $(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(LIBXCRYPT_TARBALL) $(LIBXCRYPT_TARBALL_URLS)
	$(Q) touch $@

SOURCE += $(LIBXCRYPT_SOURCE_STAMP)
libxcrypt-source: $(LIBXCRYPT_SOURCE_STAMP)
$(LIBXCRYPT_SOURCE_STAMP): $(USER_TREE_STAMP) | $(LIBXCRYPT_DOWNLOAD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Extracting upstream libxcrypt ===="
	$(Q) $(SCRIPTDIR)/extract-package $(LIBXCRYPT_BUILD_DIR) $(DOWNLOADDIR)/$(LIBXCRYPT_TARBALL)
	$(Q) touch $@

libxcrypt-configure: $(LIBXCRYPT_CONFIGURE_STAMP)
$(LIBXCRYPT_CONFIGURE_STAMP): $(LIBXCRYPT_SOURCE_STAMP) | $(DEV_SYSROOT_INIT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Configure libxcrypt-$(LIBXCRYPT_VERSION) ===="
	$(Q) cd $(LIBXCRYPT_DIR) && PATH='$(CROSSBIN):$(PATH)'	\
		$(LIBXCRYPT_DIR)/configure			\
		--prefix=/usr					\
		--host=$(TARGET)				\
		--disable-static				\
		--disable-failure-tokens			\
		--disable-werror				\
		--enable-obsolete-api=no			\
		CC=$(CROSSPREFIX)gcc				\
		CFLAGS="$(ONIE_CFLAGS)"				\
		LDFLAGS="$(ONIE_LDFLAGS)"
	$(Q) touch $@

libxcrypt-build: $(LIBXCRYPT_BUILD_STAMP)
$(LIBXCRYPT_BUILD_STAMP): $(LIBXCRYPT_CONFIGURE_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "====  Building libxcrypt-$(LIBXCRYPT_VERSION) ===="
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(LIBXCRYPT_DIR)
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(LIBXCRYPT_DIR) DESTDIR=$(DEV_SYSROOT) install
	$(Q) touch $@

libxcrypt-install: $(LIBXCRYPT_INSTALL_STAMP)
$(LIBXCRYPT_INSTALL_STAMP): $(SYSROOT_INIT_STAMP) $(LIBXCRYPT_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Installing libxcrypt in $(SYSROOTDIR) ===="
	$(Q) for f in $(LIBXCRYPT_LIBS) ; do \
		cp -a $(DEV_SYSROOT)/usr/lib/$$f $(SYSROOTDIR)/usr/lib || exit 1 ; \
	done
	$(Q) touch $@

USER_CLEAN += libxcrypt-clean
libxcrypt-clean:
	$(Q) rm -rf $(LIBXCRYPT_BUILD_DIR)
	$(Q) rm -f $(LIBXCRYPT_STAMP)
	$(Q) echo "=== Finished making $@ for $(PLATFORM)"

DOWNLOAD_CLEAN += libxcrypt-download-clean
libxcrypt-download-clean:
	$(Q) rm -f $(LIBXCRYPT_DOWNLOAD_STAMP) $(DOWNLOADDIR)/libxcrypt*

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
