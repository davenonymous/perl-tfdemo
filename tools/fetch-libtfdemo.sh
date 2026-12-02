#!/bin/sh
# Copyright 2026 davenonymous
# SPDX-License-Identifier: Artistic-1.0-Perl OR GPL-1.0-or-later
#
# Fetches the libtfdemo sources that libtfdemo.lock pins, verifies their
# SHA-256 and unpacks them into .cache/libtfdemo/<sha256>/. Prints that
# directory. A directory unpacked before is reused without a download.
#   tools/fetch-libtfdemo.sh
set -eu
cd "$(dirname "$0")/.."

lock_value() {
	value="$(sed -n "s/^$1=//p" libtfdemo.lock)"
	if [ -z "${value}" ]; then
		echo "fetch-libtfdemo.sh: libtfdemo.lock has no $1" >&2
		exit 1
	fi
	printf '%s' "${value}"
}

sha256_of() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d ' ' -f 1
	else
		shasum -a 256 "$1" | cut -d ' ' -f 1
	fi
}

url="$(lock_value url)"
sha256="$(lock_value sha256)"
target=".cache/libtfdemo/${sha256}"
if [ -f "${target}/.complete" ]; then
	printf '%s\n' "${PWD}/${target}"
	exit 0
fi

partial="${target}.partial"
rm -rf "${partial}"
mkdir -p "${partial}"
archive="${partial}/source.tar.gz"
curl --fail --silent --show-error --location --output "${archive}" "${url}"
actual="$(sha256_of "${archive}")"
if [ "${actual}" != "${sha256}" ]; then
	echo "fetch-libtfdemo.sh: ${url} has SHA-256 ${actual}, libtfdemo.lock pins ${sha256}" >&2
	rm -rf "${partial}"
	exit 1
fi
mkdir "${partial}/source"
tar -xzf "${archive}" -C "${partial}/source" --strip-components 1
rm -f "${archive}"

rm -rf "${target}"
mv "${partial}/source" "${target}"
rm -rf "${partial}"
touch "${target}/.complete"
printf '%s\n' "${PWD}/${target}"
