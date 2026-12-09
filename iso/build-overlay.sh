#!/usr/bin/env bash
# Build WerkOS custom XBPS overlay packages using Void's void-packages (xbps-src).
set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
	echo "ERROR: xbps-src must NOT run as root. Run ./iso/build-overlay.sh as a regular user." >&2
	exit 1
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK_DIR="${ROOT_DIR}/build"
VOID_PKGS_DIR="${WORK_DIR}/void-packages"
ARCH="${WERKOS_ARCH:-x86_64}"

mkdir -p "${WORK_DIR}"

if [ ! -d "${VOID_PKGS_DIR}/.git" ]; then
	echo "==> Cloning void-linux/void-packages..."
	git clone --depth=1 https://github.com/void-linux/void-packages.git "${VOID_PKGS_DIR}"
fi

if [ ! -f "${VOID_PKGS_DIR}/etc/conf" ]; then
	cat > "${VOID_PKGS_DIR}/etc/conf" <<'EOF'
XBPS_ALLOW_RESTRICTED=yes
EOF
fi

if [ ! -d "${VOID_PKGS_DIR}/masterdir" ] && [ ! -e "${VOID_PKGS_DIR}/masterdir/.xbps-chroot-ready" ]; then
	echo "==> Bootstrapping xbps-src binary-bootstrap..."
	(cd "${VOID_PKGS_DIR}" && ./xbps-src binary-bootstrap "${ARCH}")
fi

echo "==> Syncing WerkOS overlay templates into void-packages/srcpkgs..."
for pkgdir in "${ROOT_DIR}"/overlay/srcpkgs/*; do
	[ -d "${pkgdir}" ] || continue
	pkgname="$(basename "${pkgdir}")"
	rm -rf "${VOID_PKGS_DIR}/srcpkgs/${pkgname}"
	cp -a "${pkgdir}" "${VOID_PKGS_DIR}/srcpkgs/${pkgname}"
done

# Populate werkos-configs/files directly from configs/ and assets/branding/
mkdir -p "${VOID_PKGS_DIR}/srcpkgs/werkos-configs/files/branding"
cp -a "${ROOT_DIR}/configs/." "${VOID_PKGS_DIR}/srcpkgs/werkos-configs/files/"
cp -a "${ROOT_DIR}/assets/branding/." "${VOID_PKGS_DIR}/srcpkgs/werkos-configs/files/branding/"

# Inherit Void's latest x86_64-dotconfig so all GPU, Wi-Fi, and storage drivers are enabled
VOID_DOTCFG="$(find "${VOID_PKGS_DIR}/srcpkgs" -maxdepth 3 -path '*/linux*/files/x86_64-dotconfig' | sort -V | tail -n1 || true)"
if [ -n "${VOID_DOTCFG}" ] && [ -f "${VOID_DOTCFG}" ]; then
	echo "==> Using Void kernel base config: ${VOID_DOTCFG}"
	cp -f "${VOID_DOTCFG}" "${VOID_PKGS_DIR}/srcpkgs/linux-werkos/files/base-x86_64.config"
fi

PACKAGES=(
	"werkos-configs"
	"werkos-base"
	"werkos-security"
	"werkos-desktop"
	"scx-scheds"
	"werkos-gaming"
)

if [ "${BUILD_KERNEL:-1}" = "1" ]; then
	PACKAGES+=("linux-werkos")
else
	echo "==> BUILD_KERNEL=0: skipping linux-werkos compilation."
fi

for pkg in "${PACKAGES[@]}"; do
	echo "==> Building package: ${pkg}"
	(cd "${VOID_PKGS_DIR}" && ./xbps-src pkg -a "${ARCH}" "${pkg}")
done

echo "==> Overlay repository ready at: ${VOID_PKGS_DIR}/hostdir/binpkgs"
ls -la "${VOID_PKGS_DIR}/hostdir/binpkgs" || true
