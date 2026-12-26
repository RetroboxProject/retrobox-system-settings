#!/usr/bin/env bash
# Builds the component tarball of this tree: what retrobox-core installs in
# its components/ folder (bin/retrobox --install-component), for a checkout of
# retrobox-core with no packages. It holds console-settings/ with the
# component's manifest and this whole tree (bin/, libexec/, share/,
# install.sh): retrobox-console-settings and retrobox-update are found in its
# bin/, and its install.sh sets the labwc session up from there. What needs
# root and a fixed place (the polkit action, sudoers.d, retrostation's
# defaults, the Openbox xsession) only comes with the packages.
#
#   packaging/build-tarball.sh [VERSION] [OUTPUT_DIR]
#
# VERSION and OUTPUT_DIR as packaging/build-deb.sh: the latest tag, dist/.
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
VERSION="${1:-$(git -C "${ROOT}" describe --tags --abbrev=0 2>/dev/null || echo 0.0.0)}"
VERSION="${VERSION#v}"
OUT="${2:-${ROOT}/dist}"
[[ "${VERSION}" =~ ^[0-9][0-9A-Za-z.+~-]*$ ]] || { echo "build-tarball: bad version '${VERSION}'" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

stage="${WORK}/console-settings"
mkdir -p "${stage}"
cp -a "${ROOT}/bin" "${ROOT}/libexec" "${ROOT}/share" "${ROOT}/install.sh" \
  "${ROOT}/README.md" "${ROOT}/LICENSE" "${stage}/"
sed "s/@VERSION@/${VERSION}/" "${ROOT}/component.ini" >"${stage}/component.ini"
printf '%s\n' "${VERSION}" >"${stage}/VERSION"

mkdir -p "${OUT}"
tarball="${OUT}/retrobox-console-settings-${VERSION}-all.tar.gz"
tar -C "${WORK}" --owner=0 --group=0 --numeric-owner --sort=name -czf "${tarball}" console-settings
echo "${tarball}"
