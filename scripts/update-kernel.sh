#!/usr/bin/env bash
# Fetch upstream Linux kernel SHA256 + optional CachyOS BORE patch into overlay/srcpkgs/linux-werkos
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="${ROOT_DIR}/overlay/srcpkgs/linux-werkos/template"
PATCH_DIR="${ROOT_DIR}/overlay/srcpkgs/linux-werkos/files/patches"

CURRENT_VER="$(awk -F= '/^version=/{print $2}' "${TEMPLATE}")"
TARGET_VER="${1:-${CURRENT_VER}}"
MAJOR_MINOR="${TARGET_VER%.*}"
TARBALL="linux-${TARGET_VER}.tar.xz"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v6.x/${TARBALL}"
SHA_URL="https://cdn.kernel.org/pub/linux/kernel/v6.x/sha256sums.asc"

echo "==> Checking upstream sha256sums.asc for ${TARBALL}..."
SHA256="$(curl -fsSL "${SHA_URL}" | awk -v f="${TARBALL}" '$2 == f {print $1; exit}')"

if [ -z "${SHA256}" ]; then
	echo "ERROR: Could not find ${TARBALL} in ${SHA_URL}." >&2
	exit 1
fi

sed -i "s|^version=.*|version=${TARGET_VER}|" "${TEMPLATE}"
sed -i "s|^checksum=.*|checksum=${SHA256}|" "${TEMPLATE}"
echo "==> Updated ${TEMPLATE}: version=${TARGET_VER}, checksum=${SHA256}"

if [ "${FETCH_CACHY_BORE:-1}" = "1" ]; then
	mkdir -p "${PATCH_DIR}"
	BORE_URL="https://raw.githubusercontent.com/CachyOS/kernel-patches/master/${MAJOR_MINOR}/sched/0001-bore-cachy.patch"
	echo "==> Attempting to fetch CachyOS BORE patch for ${MAJOR_MINOR}..."
	if curl -fsSL "${BORE_URL}" -o "${PATCH_DIR}/0001-bore-cachy.patch.tmp"; then
		mv "${PATCH_DIR}/0001-bore-cachy.patch.tmp" "${PATCH_DIR}/0001-bore-cachy.patch"
		echo "==> Saved ${PATCH_DIR}/0001-bore-cachy.patch"
	else
		rm -f "${PATCH_DIR}/0001-bore-cachy.patch.tmp"
		echo "==> Note: BORE patch not found for ${MAJOR_MINOR} at ${BORE_URL}; continuing with mainline EEVDF + sched_ext." >&2
	fi
fi
