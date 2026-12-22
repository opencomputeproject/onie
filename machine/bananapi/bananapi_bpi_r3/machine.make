# SPDX-License-Identifier: GPL-2.0
# Banana Pi BPI-R3 (MT7986A), one-shot rescue from the existing U-Boot.
ONIE_ARCH = armv8a
SWITCH_ASIC_VENDOR = none
VENDOR_REV ?= 0
ifneq ($(VENDOR_REV),0)
  $(error Unsupported BPI-R3 revision $(VENDOR_REV))
endif
MACHINE_REV = 0
# No vendor PEN or factory EEPROM is assumed for this development board.
VENDOR_ID =
PARTITION_TYPE =
SKIP_ETHMGMT_MACS = yes
LINUX_VERSION = 6.12
LINUX_MINOR_VERSION = 123
KERNEL_DTB = mediatek/mt7986a-bananapi-bpi-r3.dtb
KERNEL_DTB_PATH = dts/$(KERNEL_DTB)

# Keep FIRMWARE_TYPE unset so onie-sysinfo reports U-Boot.
UBOOT_ENABLE = no
STRACE_ENABLE = no
MTDUTILS_ENABLE = no
I2CTOOLS_ENABLE = no
# armv8a.make selects disk provisioning utilities unconditionally.
override GPT_ENABLE = no
override PARTED_ENABLE = no
override EXT3_4_ENABLE = no
override LVM2_ENABLE = no
override KEXEC_ENABLE = no
override REQUIRE_CXX_LIBS = no

ifneq ($(filter image-bin image-updater recovery-iso recovery-initrd pxe-efi64,$(MAKECMDGOALS)),)
  $(error BPI-R3 only supports the ram-rescue image)
endif
