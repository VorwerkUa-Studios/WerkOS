#!/usr/bin/env bash
# Fetch pure upstream Linux kernel SHA256 (and optional PGP verification) from kernel.org
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEMPLATE="${ROOT_DIR}/overlay/srcpkgs/linux-werkos/template"

CURRENT_VER="$(awk -F= '/^version=/{print $2}' "${TEMPLATE}")"
TARGET_VER="${1:-${CURRENT_VER}}"
MAJOR="${TARGET_VER%%.*}"
TARBALL="linux-${TARGET_VER}.tar.xz"
BASE_URL="https://cdn.kernel.org/pub/linux/kernel/v${MAJOR}.x"
SHA_URL="${BASE_URL}/sha256sums.asc"

echo "==> Fetching official sha256sums.asc from ${SHA_URL}..."
TMP_SHA="$(mktemp)"
trap 'rm -f "${TMP_SHA}"' EXIT

curl -fsSL "${SHA_URL}" -o "${TMP_SHA}"

# Verify PGP signature if kernel.org keys exist in local GPG keyring
if command -v gpg >/dev/null 2>&1; then
	if gpg --verify "${TMP_SHA}" >/dev/null 2>&1; then
		echo "==> Verified kernel.org PGP signature on sha256sums.asc"
	else
		echo "==> Note: kernel.org PGP key not in keyring (skipping gpg --verify; import Autosigner keys for full PGP verification)." >&2
	fi
fi

SHA256="$(awk -v f="${TARBALL}" '$2 == f {print $1; exit}' "${TMP_SHA}")"

if [ -z "${SHA256}" ]; then
	echo "ERROR: Could not find ${TARBALL} in ${SHA_URL}." >&2
	exit 1
fi

sed -i "s|^version=.*|version=${TARGET_VER}|" "${TEMPLATE}"
sed -i "s|^checksum=.*|checksum=${SHA256}|" "${TEMPLATE}"
echo "==> Updated ${TEMPLATE}: version=${TARGET_VER}, checksum=${SHA256}"
