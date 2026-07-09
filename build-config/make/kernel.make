#-------------------------------------------------------------------------------
#
#  Copyright (C) 2021 Alex Doyle <adoyle@nvidia.com>
#  Copyright (C) 2021 Andriy Dobush <andriyd@nvidia.com>
#  Copyright (C) 2013,2014,2015,2017 Curt Brune <curt@cumulusnetworks.com>
#  Copyright (C) 2016 Pankaj Bansal <pankajbansal3073@gmail.com>
#
#  SPDX-License-Identifier:     GPL-2.0
#
#-------------------------------------------------------------------------------
#
# makefile fragment that defines the build of the onie cross-compiled linux kernel
#

#-------------------------------------------------------------------------------

# Prefer a version-specific kernel config if a platform ships one (the legacy
# per-version configs under conf/kernel/<release>/ are kept for the older
# machine kernels), otherwise fall back to the shared, non-versioned base.
# olddefconfig (see the .config recipe below) reconciles whichever base to the
# kernel actually being built, so a kernel bump needs no new committed config.
LINUX_CONFIG 		?= $(firstword $(wildcard conf/kernel/$(LINUX_RELEASE)/linux.$(ONIE_ARCH).config) conf/kernel/linux.$(ONIE_ARCH).config)
KERNELDIR   		= $(MBUILDDIR)/kernel
LINUXDIR   		= $(KERNELDIR)/linux

KERNEL_SRCPATCHDIR	= $(PATCHDIR)/kernel/$(LINUX_RELEASE)
MACHINE_KERNEL_PATCHDIR	?= $(MACHINEDIR)/kernel
KERNEL_PATCHDIR		= $(KERNELDIR)/patch

KERNEL_SOURCE_STAMP	= $(STAMPDIR)/kernel-source
KERNEL_PATCH_STAMP	= $(STAMPDIR)/kernel-patch
KERNEL_BUILD_STAMP	= $(STAMPDIR)/kernel-build
KERNEL_DTB_INSTALL_STAMP = $(STAMPDIR)/kernel-dtb-install
KERNEL_VMLINUZ_INSTALL_STAMP = $(STAMPDIR)/kernel-vmlinuz-install
KERNEL_INSTALL_STAMP	= $(STAMPDIR)/kernel-install
KERNEL_STAMP		= $(KERNEL_SOURCE_STAMP) \
			  $(KERNEL_PATCH_STAMP) \
			  $(KERNEL_BUILD_STAMP) \
			  $(KERNEL_INSTALL_STAMP)

KERNEL			= $(KERNEL_STAMP)

KERNEL_VMLINUZ		= $(IMAGEDIR)/$(MACHINE_PREFIX).vmlinuz
KERNEL_VMLINUZ_SIG  = $(KERNEL_VMLINUZ).sig
UPDATER_VMLINUZ		= $(MBUILDDIR)/onie.vmlinuz
UPDATER_VMLINUZ_SIG = $(UPDATER_VMLINUZ).sig

PHONY += kernel kernel-source kernel-patch kernel-config
PHONY += kernel-build kernel-install kernel-clean

#-------------------------------------------------------------------------------

LINUX_BOOTDIR   = $(LINUXDIR)/arch/$(KERNEL_ARCH)/boot

#-------------------------------------------------------------------------------

kernel: $(KERNEL_STAMP)

#---

SOURCE += $(KERNEL_PATCH_STAMP)
kernel-source: $(KERNEL_SOURCE_STAMP)
$(KERNEL_SOURCE_STAMP): $(TREE_STAMP) $(KERNEL_DOWNLOAD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Extracting Linux ===="
	$(Q) $(SCRIPTDIR)/extract-package $(KERNELDIR) $(DOWNLOADDIR)/$(LINUX_TARBALL)
	$(Q) cd $(KERNELDIR) && ln -s linux-$(LINUX_RELEASE) linux
	$(Q) touch $@

#
# The kernel patches are made up of a base set of platform independent
# patches with the current machine's platform dependent patches on
# top.
#
kernel-patch: $(KERNEL_PATCH_STAMP)
$(KERNEL_PATCH_STAMP): $(KERNEL_SRCPATCHDIR)/* $(MACHINE_KERNEL_PATCHDIR)/* $(KERNEL_SOURCE_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== patching  Linux ===="
	$(Q) [ -r $(MACHINE_KERNEL_PATCHDIR)/series ] || \
		(echo "Unable to find machine dependent kernel patch series: $(MACHINE_KERNEL_PATCHDIR)/series" && \
		exit 1)
	$(Q) mkdir -p $(KERNEL_PATCHDIR)
	$(Q) cp $(KERNEL_SRCPATCHDIR)/* $(KERNEL_PATCHDIR)
	$(Q) cat $(MACHINE_KERNEL_PATCHDIR)/series >> $(KERNEL_PATCHDIR)/series
	$(Q) $(SCRIPTDIR)/cp-machine-patches $(KERNEL_PATCHDIR) $(MACHINE_KERNEL_PATCHDIR)/series	\
		$(MACHINE_KERNEL_PATCHDIR) $(MACHINEROOT)/kernel
	$(Q) $(SCRIPTDIR)/apply-patch-series $(KERNEL_PATCHDIR)/series $(LINUXDIR)
	$(Q) touch $@

# olddefconfig (below) runs the kernel kconfig, which probes the cross
# compiler via scripts/Kconfig.include, so the toolchain must already be
# built.  Order-only so a toolchain rebuild does not force a config regen.
$(LINUXDIR)/.config : $(LINUX_CONFIG) $(KERNEL_PATCH_STAMP) | $(XTOOLS_BUILD_STAMP)
	$(Q) echo "==== Copying $(LINUX_CONFIG) to $(LINUXDIR)/.config ===="
	$(Q) cp -v $< $@
#	$(Q) cat $(MACHINE_KERNEL_PATCHDIR)/config >> $(LINUXDIR)/.config
	$(Q) echo "==== Merging patches from $(MACHINE_KERNEL_PATCHDIR)/config to $(LINUXDIR)/.config ===="
	$(Q) $(LINUXDIR)/scripts/kconfig/merge_config.sh -r -m -O  $(LINUXDIR) $(LINUXDIR)/.config $(MACHINE_KERNEL_PATCHDIR)/config
	$(Q) echo "==== Reconciling kernel config to $(LINUX_RELEASE) (olddefconfig) ===="
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(LINUXDIR) ARCH=$(KERNEL_ARCH) CROSS_COMPILE=$(CROSSPREFIX) olddefconfig
	# Modern kernels resolve CONFIG_MODULE_SIG_KEY relative to the build tree
	# and dropped the MODULE_SIG_KEY_SRCPREFIX mechanism, so rewrite a
	# configured module-signing key to the absolute path of the generated key.
	$(Q) if grep -q '^CONFIG_MODULE_SIG_KEY=' $(LINUXDIR)/.config && [ -n "$(ONIE_MODULE_SIG_KEY_SRCPREFIX)" ]; then \
		k=$$(sed -n 's/^CONFIG_MODULE_SIG_KEY="\(.*\)"/\1/p' $(LINUXDIR)/.config) ; \
		sed -i "s|^CONFIG_MODULE_SIG_KEY=.*|CONFIG_MODULE_SIG_KEY=\"$(abspath $(ONIE_MODULE_SIG_KEY_SRCPREFIX))/$$(basename $$k)\"|" $(LINUXDIR)/.config ; \
		echo "==== Set CONFIG_MODULE_SIG_KEY to $(abspath $(ONIE_MODULE_SIG_KEY_SRCPREFIX))/$$(basename $$k) ====" ; \
	fi


# Interactive update. User selects options, or not
kernel-old-config: $(LINUXDIR)/.config
	$(Q) $(MAKE) -C $(LINUXDIR) ARCH=$(KERNEL_ARCH) oldconfig

# Update kernel config - set all defaults, non-interactive
kernel-old-defconfig: $(LINUXDIR)/.config
	$(Q) $(MAKE) -C $(LINUXDIR) ARCH=$(KERNEL_ARCH) olddefconfig

# User can browse for options
kernel-config: $(LINUXDIR)/.config
	$(Q) $(MAKE) -C $(LINUXDIR) ARCH=$(KERNEL_ARCH) menuconfig

ifndef MAKE_CLEAN
LINUX_NEW_FILES	= \
	$(shell test -d $(LINUXDIR) && test -f $(KERNEL_INSTALL_STAMP) && \
	  find -L $(LINUXDIR) -mindepth 1 -newer $(KERNEL_INSTALL_STAMP) \
	    -type f -print -quit 2>/dev/null)
endif

# Pre-6.x kernels do not build cleanly with the modern GCC 14 toolchain: their
# in-tree objtool cannot parse the objects emitted by the toolchain's binutils
# (e.g. "arch/x86/entry/thunk_64.o: objtool: missing symbol table"), and GCC 14
# promotes several new warnings to errors.  For those old kernels only, skip the
# objtool stack-validation pass and relax warnings-as-errors.  Passing
# CONFIG_STACK_VALIDATION= on the command line overrides the value from .config
# in every (sub-)make, so objtool is not invoked, WITHOUT having to disable the
# RETPOLINE/ORC kconfig options that select it.  Modern kernels (6.x+) keep full
# stack validation.  The legacy GCC 8.3.0 toolchain (and an external one,
# XTOOLS_ENABLE=no) builds old kernels as before, with no such relaxation.
ifeq ($(XTOOLS_ENABLE)$(XTOOLS_LEGACY),yesno)
KERNEL_OLD_GCC_COMPAT = $(if $(shell [ "$(LINUX_MAJOR_VERSION)" -lt 6 ] 2>/dev/null && echo old),\
	CONFIG_STACK_VALIDATION= KBUILD_HOSTCFLAGS=-Wno-error KCFLAGS=-Wno-error)
endif

kernel-build: $(KERNEL_BUILD_STAMP)
$(KERNEL_BUILD_STAMP): $(KERNEL_SOURCE_STAMP) $(LINUX_NEW_FILES) $(LINUXDIR)/.config | $(XTOOLS_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Building cross linux ===="
	$(Q) PATH='$(CROSSBIN):$(PATH)'		\
	    $(MAKE) -C $(LINUXDIR)		\
		ARCH=$(KERNEL_ARCH)		\
		CROSS_COMPILE=$(CROSSPREFIX)	\
		$(KERNEL_OLD_GCC_COMPAT)	\
		V=$(V) 				\
		all
	$(Q) touch $@

kernel-dtb-install: $(KERNEL_DTB_INSTALL_STAMP)
$(KERNEL_DTB_INSTALL_STAMP): $(KERNEL_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Building device tree blob for $(PLATFORM) ===="
	$(Q) PATH='$(CROSSBIN):$(PATH)'		\
	    $(MAKE) -C $(LINUXDIR)		\
		ARCH=$(KERNEL_ARCH)		\
		CROSS_COMPILE=$(CROSSPREFIX)	\
		V=$(V) 				\
		$(KERNEL_DTB)
	$(Q) echo "==== Copy device tree blob to $(IMAGEDIR) ===="
	$(Q) cp -vf $(LINUX_BOOTDIR)/$(KERNEL_DTB_PATH) $(IMAGEDIR)/$(MACHINE_PREFIX).dtb
	$(Q) touch $@

kernel-vmlinuz-install: $(KERNEL_VMLINUZ_INSTALL_STAMP)
ifeq ($(SECURE_BOOT_ENABLE),yes)
$(KERNEL_VMLINUZ_INSTALL_STAMP): $(SBSIGNTOOL_INSTALL_STAMP) $(KERNEL_BUILD_STAMP)
else
$(KERNEL_VMLINUZ_INSTALL_STAMP): $(KERNEL_BUILD_STAMP)
endif
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) echo "==== Copy vmlinuz to $(IMAGEDIR) ===="
	$(Q) cp -vf $(KERNEL_IMAGE_FILE) $(KERNEL_VMLINUZ)
ifeq ($(SECURE_BOOT_ENABLE),yes)
	$(Q) echo "====  Signing kernel secure boot image ===="
	$(Q) cp -vf $(KERNEL_VMLINUZ) $(KERNEL_VMLINUZ).unsigned
	$(Q) sbsign --key $(ONIE_VENDOR_SECRET_KEY_PEM) \
		--cert $(ONIE_VENDOR_CERT_PEM) \
		--output $(KERNEL_VMLINUZ) $(KERNEL_VMLINUZ).unsigned
endif
ifeq ($(SECURE_GRUB),yes)
# Create detached gpg signatures for GRUB to validate files with.
	$(Q) echo "==== GPG sign vmlinuz ===="
	$(Q) fakeroot -- $(SCRIPTDIR)/gpg-sign.sh $(GPG_SIGN_SECRING) ${KERNEL_VMLINUZ}
	$(Q) ln -sf $(KERNEL_VMLINUZ_SIG) $(UPDATER_VMLINUZ_SIG)
endif
	$(Q) ln -sf $(KERNEL_VMLINUZ) $(UPDATER_VMLINUZ)
	$(Q) touch $@

kernel-install: $(KERNEL_INSTALL_STAMP)
$(KERNEL_INSTALL_STAMP): $(KERNEL_INSTALL_DEPS) $(KERNEL_BUILD_STAMP)
	$(Q) rm -f $@ && eval $(PROFILE_STAMP)
	$(Q) touch $@

MACHINE_CLEAN += kernel-clean
kernel-clean:
	$(Q) rm -rf $(KERNELDIR)
	$(Q) rm -f $(KERNEL_STAMP)
	$(Q) echo "=== Finished making $@ for $(PLATFORM)"

#-------------------------------------------------------------------------------
#
# Local Variables:
# mode: makefile-gmake
# End:
