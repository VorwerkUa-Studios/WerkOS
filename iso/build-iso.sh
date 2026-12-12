#!/usr/bin/env bash
# Assemble WerkOS bootable Live ISO via void-linux/void-mklive
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
	echo "ERROR: build-iso.sh must run as root (for chroot/xorriso/xbps)." >&2
	exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${ROOT_DIR}/build"
MKLIVE_DIR="${WORK_DIR}/void-mklive"
LOCAL_REPO="${WORK_DIR}/void-packages/hostdir/binpkgs"
OUT_DIR="${ROOT_DIR}/out"

# shellcheck source=iso/profiles/werkos-universal.conf
source "${ROOT_DIR}/iso/profiles/werkos-universal.conf"

if [ ! -d "${LOCAL_REPO}" ]; then
	echo "ERROR: Local overlay repo not found at ${LOCAL_REPO}." >&2
	echo "Run ./iso/build-overlay.sh first." >&2
	exit 1
fi

mkdir -p "${WORK_DIR}" "${OUT_DIR}"

if [ ! -d "${MKLIVE_DIR}/.git" ]; then
	echo "==> Cloning void-linux/void-mklive..."
	git clone --depth=1 https://github.com/void-linux/void-mklive.git "${MKLIVE_DIR}"
fi

# Stage live ISO overlay include tree (installer + README)
LIVE_INCLUDE="${WORK_DIR}/iso-include"
rm -rf "${LIVE_INCLUDE}"
mkdir -p "${LIVE_INCLUDE}/usr/local/sbin"
cp -a "${ROOT_DIR}/iso/overlay-include/." "${LIVE_INCLUDE}/"
cp -a "${ROOT_DIR}/installer/werkos-install.sh" "${LIVE_INCLUDE}/usr/local/sbin/werkos-install"
chmod 755 "${LIVE_INCLUDE}/usr/local/sbin/werkos-install"

# Normalize whitespace in package list
PKGS="$(printf '%s' "${WERKOS_ISO_PACKAGES}" | tr '\n' ' ' | xargs)"

KERNEL_ARG=()
if [ "${BUILD_KERNEL:-1}" = "1" ]; then
	KERNEL_ARG=(-v "linux-werkos")
fi

ISO_NAME="werkos-universal-${WERKOS_ARCH}-$(date +%Y%m%d).iso"
LIVE_SERVICES="NetworkManager dbus elogind seatd greetd earlyoom bluetoothd nftables dnscrypt-proxy werkos-zram werkos-scx"

echo "==> Building WerkOS Live ISO via void-mklive/mklive.sh..."
(
	cd "${MKLIVE_DIR}"
	./mklive.sh \
		-a "${WERKOS_ARCH}" \
		-T "${WERKOS_TITLE}" \
		-o "${OUT_DIR}/${ISO_NAME}" \
		-r "${LOCAL_REPO}" \
		-r "${WERKOS_REPO_UPSTREAM}" \
		-r "${WERKOS_REPO_NONFREE}" \
		-r "${WERKOS_REPO_MULTILIB}" \
		-I "${LIVE_INCLUDE}" \
		-p "${PKGS}" \
		-S "${LIVE_SERVICES}" \
		"${KERNEL_ARG[@]}" \
		-C "${WERKOS_KCMDLINE}"
)

if [ -f "${OUT_DIR}/${ISO_NAME}" ]; then
	sha256sum "${OUT_DIR}/${ISO_NAME}" > "${OUT_DIR}/${ISO_NAME}.sha256"
	echo "==> Generated: ${OUT_DIR}/${ISO_NAME}"
fi
