#!/usr/bin/env bash
# Validate WerkOS scripts, templates, and configs
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ERRORS=0

echo "==> Checking for CRLF line endings..."
while IFS= read -r -d '' file; do
	if grep -q $'\r' "$file" 2>/dev/null; then
		echo "ERROR: CRLF detected in $file" >&2
		ERRORS=$((ERRORS + 1))
	fi
done < <(find "${ROOT_DIR}" -maxdepth 5 -type f \( -name '*.sh' -o -name 'template' -o -name 'run' -o -name '*.conf' -o -name '*.config' \) -print0)

echo "==> Checking shell script syntax..."
for script in \
	"${ROOT_DIR}/installer/werkos-install.sh" \
	"${ROOT_DIR}/iso/build-overlay.sh" \
	"${ROOT_DIR}/iso/build-iso.sh" \
	"${ROOT_DIR}/scripts/update-kernel.sh" \
	"${ROOT_DIR}/scripts/verify-repo.sh"; do
	bash -n "${script}"
done

for shscript in \
	"${ROOT_DIR}/configs/runit/werkos-zram/run" \
	"${ROOT_DIR}/configs/runit/werkos-scx/run" \
	"${ROOT_DIR}/configs/sbctl/99-werkos-sbctl" \
	"${ROOT_DIR}/configs/bin/werkos-snapshot" \
	"${ROOT_DIR}/configs/bin/werkos-update" \
	"${ROOT_DIR}/configs/bin/werkos-game" \
	"${ROOT_DIR}/configs/desktop/labwc/autostart" \
	"${ROOT_DIR}/configs/desktop/openbox/autostart"; do
	sh -n "${shscript}"
done

echo "==> Checking xbps-src templates (xbps-src sources templates in bash)..."
for tmpl in "${ROOT_DIR}"/overlay/srcpkgs/*/template; do
	bash -n "${tmpl}"
	for req in pkgname version revision short_desc maintainer license; do
		if ! grep -q "^${req}=" "${tmpl}"; then
			echo "ERROR: Missing '${req}=' in ${tmpl}" >&2
			ERRORS=$((ERRORS + 1))
		fi
	done
done

if command -v shellcheck >/dev/null 2>&1; then
	echo "==> Running shellcheck..."
	shellcheck -S warning \
		"${ROOT_DIR}/installer/werkos-install.sh" \
		"${ROOT_DIR}/iso/build-overlay.sh" \
		"${ROOT_DIR}/iso/build-iso.sh" \
		"${ROOT_DIR}/scripts/update-kernel.sh" \
		"${ROOT_DIR}/scripts/verify-repo.sh" \
		"${ROOT_DIR}/configs/runit/werkos-zram/run" \
		"${ROOT_DIR}/configs/runit/werkos-scx/run" \
		"${ROOT_DIR}/configs/sbctl/99-werkos-sbctl" \
		"${ROOT_DIR}/configs/bin/werkos-snapshot" \
		"${ROOT_DIR}/configs/bin/werkos-update" \
		"${ROOT_DIR}/configs/bin/werkos-game"
fi

if command -v xmllint >/dev/null 2>&1; then
	echo "==> Validating XML configs..."
	xmllint --noout "${ROOT_DIR}/configs/desktop/labwc/rc.xml"
	xmllint --noout "${ROOT_DIR}/configs/desktop/openbox/rc.xml"
fi

if [ "${ERRORS}" -gt 0 ]; then
	echo "FAILED with ${ERRORS} error(s)." >&2
	exit 1
fi

echo "==> All WerkOS repository checks passed!"
