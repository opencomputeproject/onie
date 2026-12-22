#-------------------------------------------------------------------------------
#
#  Copyright (C) 2026 Brad House <bhouse@nexthop.ai>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# This is a makefile fragment that installs the CA certificates that
# "openssl s_client" (and so busybox wget, with HTTPS_ENABLE=yes) trusts.
#
# OpenSSL is built with --prefix=/usr and no --openssldir, so its default
# CA file is /usr/ssl/cert.pem.  That file is the Mozilla CA bundle as
# extracted by the curl project (https://curl.se/docs/caextract.html),
# followed by any site CAs in HTTPS_CA_EXTRA.  With HTTPS_CA_ONLY=yes it
# holds only the site CAs.
#
# The bundle is dated, and pinned like any other package: to refresh it,
# change CA_BUNDLE_VERSION and its upstream/cacert-<date>.pem.sha512.  The
# date is recorded as onie_ca_bundle_date in /etc/machine.conf.
#

ifneq ($(HTTPS_CA_ONLY),yes)
CA_BUNDLE_VERSION	= 2026-12-03
CA_BUNDLE_TARBALL	= cacert-$(CA_BUNDLE_VERSION).pem
CA_BUNDLE_TARBALL_URLS	+= $(ONIE_MIRROR) https://curl.se/ca
CA_BUNDLE_MOZILLA	= $(DOWNLOADDIR)/$(CA_BUNDLE_TARBALL)
CA_BUNDLE_DOWNLOAD_STAMP = $(DOWNLOADDIR)/ca-bundle-$(CA_BUNDLE_VERSION)-download
endif

CA_BUNDLE_INSTALL_STAMP	= $(STAMPDIR)/ca-bundle-install
CA_BUNDLE_FILE		= $(SYSROOTDIR)/usr/ssl/cert.pem

# HTTPS_CA_EXTRA entries are PEM files or directories of *.pem / *.crt.
CA_BUNDLE_EXTRA_FILES	= $(foreach p,$(HTTPS_CA_EXTRA),$(if $(wildcard $(p)/.),\
			    $(sort $(wildcard $(p)/*.pem $(p)/*.crt)),$(p)))

ifeq ($(HTTPS_CA_ONLY),yes)
  ifeq ($(strip $(CA_BUNDLE_EXTRA_FILES)),)
    $(error HTTPS_CA_ONLY=yes needs at least one certificate in HTTPS_CA_EXTRA)
  endif
endif
$(foreach f,$(CA_BUNDLE_EXTRA_FILES),$(if $(wildcard $(f)),,\
	$(error HTTPS_CA_EXTRA: no such file: $(f))))

PHONY += ca-bundle ca-bundle-download ca-bundle-install ca-bundle-clean \
	 ca-bundle-download-clean

ca-bundle: $(CA_BUNDLE_INSTALL_STAMP)

ca-bundle-download: $(CA_BUNDLE_DOWNLOAD_STAMP)
ifneq ($(HTTPS_CA_ONLY),yes)
DOWNLOAD += $(CA_BUNDLE_DOWNLOAD_STAMP)
$(CA_BUNDLE_DOWNLOAD_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting the Mozilla CA bundle ===="
	$(Q) $(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(CA_BUNDLE_TARBALL) $(CA_BUNDLE_TARBALL_URLS)
	$(Q) touch $@
endif

ca-bundle-install: $(CA_BUNDLE_INSTALL_STAMP)
$(CA_BUNDLE_INSTALL_STAMP): $(SYSROOT_INIT_STAMP) $(OPENSSL_INSTALL_STAMP) \
			    $(CA_BUNDLE_DOWNLOAD_STAMP) $(CA_BUNDLE_EXTRA_FILES)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Installing the CA bundle in $(SYSROOTDIR) ===="
	$(Q) for f in $(CA_BUNDLE_EXTRA_FILES) ; do \
		grep -q -- '-----BEGIN CERTIFICATE-----' $$f || \
			{ echo "ERROR: HTTPS_CA_EXTRA: no PEM certificate in $$f" ; exit 1 ; } ; \
	     done
	$(Q) mkdir -p $(dir $(CA_BUNDLE_FILE))
	$(Q) rm -f $(CA_BUNDLE_FILE)
	$(Q) for f in $(CA_BUNDLE_MOZILLA) $(CA_BUNDLE_EXTRA_FILES) ; do \
		echo "## $$(basename $$f)" ; cat $$f ; echo ; \
	     done > $(CA_BUNDLE_FILE)
	$(Q) chmod 644 $(CA_BUNDLE_FILE)
	$(Q) echo "  $$(grep -c -- '-----BEGIN CERTIFICATE-----' $(CA_BUNDLE_FILE)) CA certificates in /usr/ssl/cert.pem"
	$(Q) touch $@

MACHINE_CLEAN += ca-bundle-clean
ca-bundle-clean:
	$(Q) rm -f $(CA_BUNDLE_INSTALL_STAMP)
	$(Q) echo "=== Finished making $@ for $(PLATFORM)"

DOWNLOAD_CLEAN += ca-bundle-download-clean
ca-bundle-download-clean:
	$(Q) rm -f $(CA_BUNDLE_DOWNLOAD_STAMP) $(DOWNLOADDIR)/cacert-*.pem

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
