# SPDX-License-Identifier: GPL-2.0
# The RAM and SD FITs share a kernel build tree. Regenerate .config from
# the base fragments when switching profiles, including SD back to RAM.
R3_MODE = ram
R3_SD_TARGETS = sd-rescue sd-local %-sd.itb %-sd-local.itb
ifneq ($(filter $(R3_SD_TARGETS),$(MAKECMDGOALS)),)
  ifneq ($(filter-out $(R3_SD_TARGETS),$(MAKECMDGOALS)),)
    $(error Build SD rescue separately from other targets)
  endif
  R3_MODE = sd
  R3_SD_CONFIG = $(MACHINEDIR)/sd.config
endif

$(STAMPDIR)/r3-mode-$(R3_MODE): | $(TREE_STAMP)
	$(Q) rm -f $(STAMPDIR)/r3-mode-ram $(STAMPDIR)/r3-mode-sd
	$(Q) touch $@

$(LINUXDIR)/.config: $(STAMPDIR)/r3-mode-$(R3_MODE) $(R3_SD_CONFIG)

$(STAMPDIR)/r3-config: $(LINUXDIR)/.config
ifeq ($(R3_MODE),sd)
	$(Q) $(LINUXDIR)/scripts/kconfig/merge_config.sh -m -O $(LINUXDIR) \
		$(LINUXDIR)/.config $(R3_SD_CONFIG)
endif
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(LINUXDIR) \
		ARCH=$(KERNEL_ARCH) CROSS_COMPILE=$(CROSSPREFIX) olddefconfig
	$(Q) touch $@

$(KERNEL_BUILD_STAMP): $(STAMPDIR)/r3-config

# Keep the installed boot chain. This machine has no flash updater or
# embedded U-Boot binary. Keep the default FIT storage-disabled.
IMAGE = ram-rescue
PLATFORM_IMAGE_COMPLETE = $(ITB_IMAGE)
R3_OVERLAY = $(MBUILDDIR)/rescue.dtbo
R3_DTB = $(IMAGEDIR)/$(MACHINE_PREFIX).dtb
R3_RESCUE_DTB = $(MBUILDDIR)/rescue.dtb

$(R3_OVERLAY): $(MACHINEDIR)/rescue.dtso | $(TREE_STAMP)
	$(Q) dtc -@ -I dts -O dtb -o $@ $<

$(R3_RESCUE_DTB): $(KERNEL_DTB_INSTALL_STAMP) $(R3_OVERLAY)
	$(Q) fdtoverlay -i $(R3_DTB) -o $@ $(R3_OVERLAY)

$(ITB_IMAGE): $(KERNEL_INSTALL_STAMP) $(SYSROOT_CPIO_XZ) $(R3_RESCUE_DTB) \
              $(MACHINEDIR)/rescue.its
	$(Q) cp $(MACHINEDIR)/rescue.its $(MBUILDDIR)/rescue.its
	$(Q) ln -sf $(SYSROOT_CPIO_XZ) $(MBUILDDIR)/rescue.initrd
	$(Q) mkimage -f $(MBUILDDIR)/rescue.its $@.tmp
	$(Q) mv $@.tmp $@

PHONY += ram-rescue
ram-rescue: $(ITB_IMAGE)
	$(Q) echo "RAM rescue FIT: $(ITB_IMAGE)"

# Apply Linux's four-bit SD overlay last. Keep SPI and all LAN ports disabled.
R3_SD_DTB = $(MBUILDDIR)/rescue-sd.dtb
R3_SD_OVERLAY = $(LINUX_BOOTDIR)/$(KERNEL_DTB_PATH:.dtb=-sd.dtbo)
R3_SD_FIT = $(IMAGEDIR)/$(MACHINE_PREFIX)-sd.itb
R3_LOCAL_FIT = $(IMAGEDIR)/$(MACHINE_PREFIX)-sd-local.itb

$(R3_SD_DTB): $(R3_RESCUE_DTB)
	$(Q) fdtoverlay -i $< -o $@ $(R3_SD_OVERLAY)

# Never reuse a local enrollment or put one into a generic rescue FIT.
PHONY += sd-rescue sd-local
sd-rescue: $(R3_SD_FIT)
	$(Q) echo "SD rescue FIT: $<"

sd-local: $(R3_LOCAL_FIT)
	$(Q) echo "Private SD rescue FIT: $<"

.PHONY: $(R3_LOCAL_FIT)
$(R3_SD_FIT) $(R3_LOCAL_FIT): $(KERNEL_INSTALL_STAMP) $(SYSROOT_CPIO_XZ) \
                             $(R3_SD_DTB) $(MACHINEDIR)/rescue.its \
                             $(MACHINEDIR)/make-sd-fit.sh
	$(Q) $(MACHINEDIR)/make-sd-fit.sh $(MBUILDDIR) $(SYSROOT_CPIO_XZ) $@ \
		$(if $(filter $(R3_LOCAL_FIT),$@),"$${R3_SD_ROOT:?set R3_SD_ROOT for sd-local}")
