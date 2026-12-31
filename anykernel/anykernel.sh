### AnyKernel3 Ramdisk Mod Script
## GaleAether kernel-only package for Redmi 13C / POCO C65 (gale/gust)
## Based on AnyKernel3 by osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=GaleAether for Redmi 13C / POCO C65 (gale/gust)
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
do.check_boot_version=0
device.name1=gale
device.name2=gust
device.name3=gale_p
device.name4=gust_p
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
keycheck.timeout=10
'; } # end properties


### AnyKernel install
## boot shell variables
block=boot
is_slot_device=auto
ramdisk_compression=auto
patch_vbmeta_flag=auto
no_magisk_check=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

# The target ROM must already run a 6.6 GKI kernel; 4.19 ROMs are not supported.
kernel_version=$(cat /proc/version | awk '{print $3}')
case "$kernel_version" in
    6.6.*) ;;
    *) abort "GaleAether requires a 6.6 ROM/kernel base (found: $kernel_version). Aborting." ;;
esac

ui_print " " "  -> GaleAether kernel-only AnyKernel3 package"
ui_print "  -> Current kernel: $kernel_version"

# boot install: replace only the kernel, keep the existing ramdisk/dtb/modules
split_boot
if [ -f "$SPLITIMG/ramdisk.cpio" ]; then
    unpack_ramdisk
    write_boot
else
    flash_boot
fi
