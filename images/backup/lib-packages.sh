#!/bin/bash
# Prints the Debian packages that own the shared libraries the given
# packages' ELF files link, one per line, sorted, minus the given packages.
#
#   lib-packages.sh <package>...
#
# Used by images/backup/Dockerfile so the distroless rootfs carries exactly
# the libraries its tools need. Fails if a library has no owning package.
set -euo pipefail

for pkg in "$@"; do dpkg-query -L "$pkg"; done \
  | while read -r f; do
      [ -f "$f" ] && [ ! -L "$f" ] || continue
      [ "$(head -c4 "$f" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
      ldd "$f" 2>/dev/null || true
    done \
  | awk '$2 == "=>" && $3 ~ /^\// {print $3}' | sort -u \
  | while read -r lib; do
      real="$(readlink -f "$lib")"
      owner="$(dpkg-query -S "$real" 2>/dev/null || dpkg-query -S "${real#/usr}" 2>/dev/null)" \
        || { echo "lib-packages: no package owns $lib" >&2; exit 1; }
      echo "${owner%%:*}"
    done \
  | sort -u \
  | grep -vxF -f <(printf '%s\n' "$@") || true
