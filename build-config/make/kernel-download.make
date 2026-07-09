#-------------------------------------------------------------------------------
#
#  Copyright (C) 2020 Alex Doyle <adoyle@nvidia.com>
#  Copyright (C) 2013,2014,2016,2017 Curt Brune <curt@cumulusnetworks.com>
#  Copyright (C) 2014 david_yang <david_yang@accton.com>
#  Copyright (C) 2015 Carlos Cardenas <carlos@cumulusnetworks.com>
#  Copyright (C) 2016 Pankaj Bansal <pankajbansal3073@gmail.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# makefile fragment that defines the download of the kernel version
#

#-------------------------------------------------------------------------------
# Need the Linux kernel downloaded before building xtools

# The kernel this tree builds by default.  A machine that sets another
# LINUX_VERSION / LINUX_MINOR_VERSION pins its kernel, and the build warns
# about it (make/toolchain-check.make, README.toolchain.md).
LINUX_DEFAULT_VERSION		= 6.18
LINUX_DEFAULT_MINOR_VERSION	= 35

LINUX_VERSION		?= $(LINUX_DEFAULT_VERSION)
LINUX_MAJOR_VERSION	= $(firstword $(subst ., ,$(LINUX_VERSION)))
LINUX_MINOR_VERSION	?= $(LINUX_DEFAULT_MINOR_VERSION)
LINUX_RELEASE		?= $(LINUX_VERSION).$(LINUX_MINOR_VERSION)
LINUX_TARBALL		?= linux-$(LINUX_RELEASE).tar.xz
export LINUX_TARBALL
export LINUX_RELEASE
LINUX_TARBALL_URLS	+= $(ONIE_MIRROR) https://www.kernel.org/pub/linux/kernel/v$(LINUX_MAJOR_VERSION).x

KERNEL_DOWNLOAD_STAMP	= $(DOWNLOADDIR)/kernel-$(LINUX_RELEASE)-download

PHONY += kernel-download kernel-download-clean

DOWNLOAD += $(KERNEL_DOWNLOAD_STAMP)
kernel-download: $(KERNEL_DOWNLOAD_STAMP)
$(KERNEL_DOWNLOAD_STAMP): $(PROJECT_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Getting Linux ===="
	$(Q) $(SCRIPTDIR)/fetch-package $(DOWNLOADDIR) $(UPSTREAMDIR) \
		$(LINUX_TARBALL) $(LINUX_TARBALL_URLS)
	$(Q) touch $@

DOWNLOAD_CLEAN += kernel-download-clean
kernel-download-clean:
	$(Q) rm -f $(KERNEL_DOWNLOAD_STAMP) $(DOWNLOADDIR)/$(LINUX_TARBALL)

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
