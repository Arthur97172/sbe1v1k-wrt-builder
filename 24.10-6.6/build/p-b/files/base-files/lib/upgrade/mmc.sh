#
# Copyright (C) 2016 lede-project.org
#

# this can be used as a generic mmc upgrade script
# just add a device entry in platform.sh,
# define "kernelname" and "rootfsname" and call mmc_do_upgrade
#
# The overlay lives on a dedicated rootfs_data partition (SBE1V1K: p29,
# PARTNAME=rootfs_data, 512 MiB, f2fs), *not* in a loop device at the tail
# of the rootfs partition.  After flashing kernel and rootfs:
#   -n (no keep-config): zero the first 4 KiB of rootfs_data.  fstools then
#       identifies the volume as unformatted and formats it at preinit.
#   -k (keep-config): dd the gzip'd config tarball ($UPGRADE_BACKUP) to the
#       start of rootfs_data.  fstools detects FS_TARGZ, formats the volume
#       and restores /tmp/sysupgrade.tar before the overlay is mounted.

. /lib/functions.sh

mmc_do_upgrade() {
	local tar_file="$1"
	local rootfs=
	local kernel=

	[ -z "$kernel" ] && kernel=$(find_mmc_part ${kernelname})
	[ -z "$rootfs" ] && rootfs=$(find_mmc_part ${rootfsname})

	[ -z "$kernel" ] && echo "Upgrade failed: kernel partition not found! Rebooting..." && reboot -f
	[ -z "$rootfs" ] && echo "Upgrade failed: rootfs partition not found! Rebooting..." && reboot -f

	mmc_do_flash $tar_file $kernel $rootfs

	return 0
}

mmc_do_flash() {
	local tar_file=$1
	local kernel=$2
	local rootfs=$3

	# keep sure its unbound (earlier images kept the overlay in a loop device
	# on the rootfs tail)
	losetup --detach-all || {
		echo Failed to detach all loop devices. Skip this try.
		reboot -f
	}

	# use the first found directory in the tar archive
	local board_dir=$(tar tf $tar_file | grep -m 1 '^sysupgrade-.*/$')
	board_dir=${board_dir%/}

	echo "flashing kernel to $kernel"
	tar xf $tar_file ${board_dir}/kernel -O >$kernel

	echo "flashing rootfs to ${rootfs}"
	tar xf $tar_file ${board_dir}/root -O >"${rootfs}"

	local data=$(find_mmc_part rootfs_data)
	if [ -z "$data" ]; then
		# Degraded: no data partition.  The image keeps its padded rootfs,
		# so fstools' rootdisk driver still creates a small loop overlay at
		# the squashfs tail instead of failing to mount /overlay.
		echo "WARNING: rootfs_data partition not found; overlay will fall back to rootfs tail"
	elif [ -z "$UPGRADE_BACKUP" ]; then
		echo "clearing rootfs_data ($data) for a fresh overlay"
		dd if=/dev/zero of="$data" bs=512 count=8 || {
			echo "Failed to clear rootfs_data."
			sleep 10
			reboot -f
		}
	else
		echo "storing config backup on $data"
		dd if="$UPGRADE_BACKUP" of="$data" bs=512 || {
			echo "Failed to store config backup."
			sleep 10
			reboot -f
		}
	fi

	sync
	umount -a
	reboot -f
}
