# SPDX-License-Identifier: GPL-2.0
# Expand the small base and machine fragments before the noninteractive build.
$(STAMPDIR)/r3-config: $(LINUXDIR)/.config
	$(Q) PATH='$(CROSSBIN):$(PATH)' $(MAKE) -C $(LINUXDIR) \
		ARCH=$(KERNEL_ARCH) CROSS_COMPILE=$(CROSSPREFIX) olddefconfig
	$(Q) touch $@

$(KERNEL_BUILD_STAMP): $(STAMPDIR)/r3-config

# Keep the installed boot chain. This machine has no flash updater or
# embedded U-Boot binary. The only product is a self-contained RAM FIT.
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
