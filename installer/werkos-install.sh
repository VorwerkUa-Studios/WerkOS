#!/usr/bin/env bash
# WerkOS Installer (LUKS2 Argon2id + Btrfs zstd + BIOS/UEFI + Labwc/Openbox)
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
	echo "ERROR: Please run werkos-install as root (sudo werkos-install)." >&2
	exit 1
fi

MNT="/mnt"
REPO_UPSTREAM="${WERKOS_REPO_UPSTREAM:-https://repo-default.voidlinux.org/current}"
REPO_NONFREE="${WERKOS_REPO_NONFREE:-https://repo-default.voidlinux.org/current/nonfree}"
REPO_MULTILIB="${WERKOS_REPO_MULTILIB:-https://repo-default.voidlinux.org/current/multilib}"
REPO_OVERLAY="${WERKOS_REPO_OVERLAY:-}"

detect_firmware() {
	if [ -d /sys/firmware/efi ]; then
		echo "uefi"
	else
		echo "bios"
	fi
}

detect_cipher() {
	if grep -qw aes /proc/cpuinfo; then
		echo "aes-xts-plain64:512"
	else
		# Faster software crypto on older CPUs without AES-NI
		echo "xchacha12,aes-adiantum-plain64:256"
	fi
}

cleanup() {
	set +e
	umount -R "${MNT}" 2>/dev/null || true
	cryptsetup close werkos_crypt 2>/dev/null || true
}
trap cleanup EXIT

FIRMWARE="$(detect_firmware)"
CIPHER_SPEC="$(detect_cipher)"
CIPHER="${CIPHER_SPEC%%:*}"
KEYSIZE="${CIPHER_SPEC##*:}"

echo "=========================================="
echo " WerkOS Universal Installer (Void Linux)  "
echo "=========================================="
echo "Firmware mode : ${FIRMWARE}"
echo "LUKS2 cipher  : ${CIPHER} (${KEYSIZE}-bit)"
echo ""
echo "Installation source:"
echo "  1) Offline (from this Live ISO - recommended, fast, no internet needed)"
echo "  2) Online  (download fresh packages via XBPS)"
read -r -p "Choose mode [1]: " INSTALL_CHOICE
INSTALL_MODE="offline"
if [ "${INSTALL_CHOICE:-1}" = "2" ] || [ "${1:-}" = "--online" ]; then
	INSTALL_MODE="online"
fi
echo "Install mode  : ${INSTALL_MODE}"
echo ""
lsblk -d -p -n -o NAME,SIZE,MODEL
echo ""

read -r -p "Target disk (e.g. /dev/nvme0n1 or /dev/sda): " DISK
if [ ! -b "${DISK}" ]; then
	echo "ERROR: '${DISK}' is not a valid block device." >&2
	exit 1
fi

echo "WARNING: ALL DATA ON ${DISK} WILL BE PERMANENTLY ERASED!"
read -r -p "Type YES to continue: " CONFIRM
if [ "${CONFIRM}" != "YES" ]; then
	echo "Aborted."
	exit 1
fi

read -r -p "Hostname [werkos]: " HOSTNAME
HOSTNAME="${HOSTNAME:-werkos}"

read -r -p "Username [gamer]: " USERNAME
USERNAME="${USERNAME:-gamer}"

read -r -p "Timezone [Europe/Kyiv]: " TIMEZONE
TIMEZONE="${TIMEZONE:-Europe/Kyiv}"

read -r -s -p "LUKS2 disk encryption passphrase: " LUKS_PASS
echo ""
read -r -s -p "Confirm LUKS2 passphrase: " LUKS_PASS2
echo ""
if [ -z "${LUKS_PASS}" ] || [ "${LUKS_PASS}" != "${LUKS_PASS2}" ]; then
	echo "ERROR: Passphrases do not match or are empty." >&2
	exit 1
fi

read -r -s -p "User password for '${USERNAME}': " USER_PASS
echo ""
if [ -z "${USER_PASS}" ]; then
	echo "ERROR: User password cannot be empty." >&2
	exit 1
fi

# Determine partition naming (nvme0n1p1 vs sda1)
part_path() {
	local dev="$1"
	local num="$2"
	if [[ "${dev}" =~ [0-9]$ ]]; then
		echo "${dev}p${num}"
	else
		echo "${dev}${num}"
	fi
}

echo "==> Partitioning ${DISK} (${FIRMWARE})..."
wipefs -af "${DISK}"
parted -s "${DISK}" mklabel gpt

if [ "${FIRMWARE}" = "uefi" ]; then
	parted -s "${DISK}" mkpart ESP fat32 1MiB 513MiB
	parted -s "${DISK}" set 1 esp on
	parted -s "${DISK}" mkpart BOOT ext4 513MiB 1537MiB
	parted -s "${DISK}" mkpart WERKOS 1537MiB 100%
	EFI_PART="$(part_path "${DISK}" 1)"
	BOOT_PART="$(part_path "${DISK}" 2)"
	CRYPT_PART="$(part_path "${DISK}" 3)"
	mkfs.fat -F32 -n WERKOS_EFI "${EFI_PART}"
	mkfs.ext4 -F -L WERKOS_BOOT "${BOOT_PART}"
else
	parted -s "${DISK}" mkpart BIOSBOOT 1MiB 3MiB
	parted -s "${DISK}" set 1 bios_grub on
	parted -s "${DISK}" mkpart BOOT ext4 3MiB 1027MiB
	parted -s "${DISK}" mkpart WERKOS 1027MiB 100%
	BOOT_PART="$(part_path "${DISK}" 2)"
	CRYPT_PART="$(part_path "${DISK}" 3)"
	mkfs.ext4 -F -L WERKOS_BOOT "${BOOT_PART}"
fi

echo "==> Formatting LUKS2 container on ${CRYPT_PART}..."
printf '%s' "${LUKS_PASS}" | cryptsetup luksFormat \
	--type luks2 \
	--pbkdf argon2id \
	--cipher "${CIPHER}" \
	--key-size "${KEYSIZE}" \
	--hash sha256 \
	--batch-mode \
	--key-file - \
	"${CRYPT_PART}"

printf '%s' "${LUKS_PASS}" | cryptsetup open --key-file - "${CRYPT_PART}" werkos_crypt

echo "==> Creating Btrfs filesystem and subvolumes..."
mkfs.btrfs -f -L WERKOS_ROOT /dev/mapper/werkos_crypt
mount /dev/mapper/werkos_crypt "${MNT}"

btrfs subvolume create "${MNT}/@"
btrfs subvolume create "${MNT}/@home"
btrfs subvolume create "${MNT}/@games"
btrfs subvolume create "${MNT}/@snapshots"
btrfs subvolume create "${MNT}/@var_log"
# Disable CoW on @games to prevent fragmentation of large game archives
chattr +C "${MNT}/@games"
umount "${MNT}"

BTRFS_OPTS="rw,noatime,compress=zstd:3,discard=async,space_cache=v2"
mount -o "${BTRFS_OPTS},subvol=@" /dev/mapper/werkos_crypt "${MNT}"
mkdir -p "${MNT}/home" "${MNT}/var/lib/games" "${MNT}/.snapshots" "${MNT}/var/log" "${MNT}/boot"
mount -o "${BTRFS_OPTS},subvol=@home" /dev/mapper/werkos_crypt "${MNT}/home"
mount -o "rw,noatime,nodatacow,discard=async,space_cache=v2,subvol=@games" /dev/mapper/werkos_crypt "${MNT}/var/lib/games"
mount -o "${BTRFS_OPTS},subvol=@snapshots" /dev/mapper/werkos_crypt "${MNT}/.snapshots"
mount -o "${BTRFS_OPTS},subvol=@var_log" /dev/mapper/werkos_crypt "${MNT}/var/log"

mount "${BOOT_PART}" "${MNT}/boot"
if [ "${FIRMWARE}" = "uefi" ]; then
	mkdir -p "${MNT}/boot/efi"
	mount "${EFI_PART}" "${MNT}/boot/efi"
fi

if [ "${INSTALL_MODE}" = "offline" ]; then
	echo "==> Copying live WerkOS system offline into ${MNT}..."
	tar --one-file-system --xattrs --acls -C / -cpf - \
		--exclude='./dev/*' \
		--exclude='./proc/*' \
		--exclude='./sys/*' \
		--exclude='./run/*' \
		--exclude='./tmp/*' \
		--exclude='./mnt/*' \
		--exclude='./media/*' \
		--exclude='./boot/efi/*' \
		--exclude='./var/tmp/*' \
		--exclude='./var/cache/xbps/*' \
		--exclude='./lost+found' \
		. | tar --xattrs --acls -C "${MNT}" -xpf -
	mkdir -p "${MNT}/dev" "${MNT}/proc" "${MNT}/sys" "${MNT}/run" "${MNT}/tmp" "${MNT}/mnt"
	chmod 1777 "${MNT}/tmp"
else
	echo "==> Bootstrapping WerkOS packages online into ${MNT}..."
	mkdir -p "${MNT}/var/db/xbps/keys"
	cp /var/db/xbps/keys/* "${MNT}/var/db/xbps/keys/" 2>/dev/null || true

	REPO_ARGS=(-R "${REPO_UPSTREAM}" -R "${REPO_NONFREE}" -R "${REPO_MULTILIB}")
	if [ -n "${REPO_OVERLAY}" ]; then
		REPO_ARGS=(-R "${REPO_OVERLAY}" "${REPO_ARGS[@]}")
	fi

	GRUB_PKG="grub-i386-pc"
	if [ "${FIRMWARE}" = "uefi" ]; then
		GRUB_PKG="grub-x86_64-efi"
	fi

	XBPS_ARCH=x86_64 xbps-install -Sy -r "${MNT}" "${REPO_ARGS[@]}" \
		werkos-base werkos-desktop werkos-gaming werkos-security linux-werkos linux-werkos-headers \
		sof-firmware intel-ucode \
		mesa-dri-32bit mesa-vulkan-radeon-32bit mesa-vulkan-intel-32bit vulkan-loader-32bit \
		"${GRUB_PKG}" efibootmgr
fi

CRYPT_UUID="$(blkid -s UUID -o value "${CRYPT_PART}")"
ROOT_UUID="$(blkid -s UUID -o value /dev/mapper/werkos_crypt)"

echo "==> Writing /etc/fstab and /etc/crypttab..."
cat > "${MNT}/etc/crypttab" <<EOF
werkos_crypt UUID=${CRYPT_UUID} none luks,discard
EOF

cat > "${MNT}/etc/fstab" <<EOF
UUID=${ROOT_UUID} /              btrfs ${BTRFS_OPTS},subvol=@         0 0
UUID=${ROOT_UUID} /home          btrfs ${BTRFS_OPTS},subvol=@home     0 0
UUID=${ROOT_UUID} /var/lib/games btrfs rw,noatime,nodatacow,discard=async,space_cache=v2,subvol=@games 0 0
UUID=${ROOT_UUID} /.snapshots    btrfs ${BTRFS_OPTS},subvol=@snapshots 0 0
UUID=${ROOT_UUID} /var/log       btrfs ${BTRFS_OPTS},subvol=@var_log  0 0
tmpfs             /tmp           tmpfs defaults,noatime,nodev,nosuid,mode=1777 0 0
EOF

BOOT_UUID="$(blkid -s UUID -o value "${BOOT_PART}")"
echo "UUID=${BOOT_UUID} /boot ext4 defaults,noatime 0 2" >> "${MNT}/etc/fstab"
if [ "${FIRMWARE}" = "uefi" ]; then
	EFI_UUID="$(blkid -s UUID -o value "${EFI_PART}")"
	echo "UUID=${EFI_UUID} /boot/efi vfat defaults,noatime 0 2" >> "${MNT}/etc/fstab"
fi

echo "==> Configuring system inside chroot..."
mount --rbind /sys "${MNT}/sys" && mount --make-rslave "${MNT}/sys"
mount --rbind /dev "${MNT}/dev" && mount --make-rslave "${MNT}/dev"
mount --rbind /proc "${MNT}/proc" && mount --make-rslave "${MNT}/proc"

chroot "${MNT}" /bin/bash -euo pipefail <<CHROOT_EOF
echo "${HOSTNAME}" > /etc/hostname
ln -sf "/usr/share/zoneinfo/${TIMEZONE}" /etc/localtime

# Remove live-session user and live-only overrides when installed offline
if id anon >/dev/null 2>&1; then
	userdel -r anon 2>/dev/null || true
fi
rm -f /etc/sudoers.d/99-void-live /etc/sudoers.d/void-live /etc/ssh/ssh_host_*
rm -f /etc/runit/runsvdir/default/agetty-autologin*
if command -v dbus-uuidgen >/dev/null 2>&1; then
	rm -f /etc/machine-id
	dbus-uuidgen --ensure=/etc/machine-id
fi

useradd -m -G wheel,video,audio,input,storage,seatd,bluetooth -s /bin/bash "${USERNAME}"
echo "${USERNAME}:${USER_PASS}" | chpasswd
passwd -l root

# Allow wheel sudo access
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# Configure GRUB (unencrypted /boot lets dracut decrypt LUKS2 Argon2id at full CPU speed)
sed -i "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"rd.luks.uuid=${CRYPT_UUID} rd.auto=1 lsm=landlock,lockdown,yama,integrity,apparmor,bpf apparmor=1 security=apparmor zswap.enabled=0 quiet\"|" /etc/default/grub

# Enable core WerkOS runit services
for svc in NetworkManager dbus elogind seatd greetd nftables dnscrypt-proxy earlyoom bluetoothd power-profiles-daemon werkos-zram werkos-scx chronyd; do
	if [ -d "/etc/sv/\${svc}" ]; then
		ln -sf "/etc/sv/\${svc}" "/etc/runit/runsvdir/default/\${svc}"
	fi
done

# Configure greetd with both Wayland (Labwc) and X11 fallback (Openbox) sessions
mkdir -p /etc/greetd
cat > /etc/greetd/config.toml <<GREETD
[terminal]
vt = 7

[default_session]
command = "tuigreet --time --remember --remember-session --sessions /usr/share/wayland-sessions:/usr/share/xsessions"
user = "_greeter"
GREETD

if [ "${FIRMWARE}" = "uefi" ]; then
	grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=WerkOS --modules="tpm" --disable-shim-lock --recheck
else
	grub-install --target=i386-pc --recheck "${DISK}"
fi

xbps-reconfigure -fa
grub-mkconfig -o /boot/grub/grub.cfg
CHROOT_EOF

echo ""
echo "=========================================="
echo " WerkOS installation complete!"
echo " Reboot and remove the live USB."
if [ "${FIRMWARE}" = "uefi" ]; then
	echo " Optional Secure Boot setup (after enabling Setup Mode in BIOS/UEFI):"
	echo "   sudo sbctl create-keys"
	echo "   sudo sbctl enroll-keys --microsoft"
	echo "   sudo sbctl sign -s /boot/efi/EFI/WerkOS/grubx64.efi"
	echo "   for k in /boot/vmlinuz-*; do sudo sbctl sign -s \"\$k\"; done"
fi
echo "=========================================="
