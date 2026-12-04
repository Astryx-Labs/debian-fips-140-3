#!/usr/bin/env bash
# Installs the pinned Helm release into DIR after checking its SHA-256, and
# prints DIR (for $GITHUB_PATH). Used by build.yml's chart jobs.
#
#   scripts/install-helm.sh DIR
#
# Pinned by version and checksum like every other download in this repository
# (NIST SP 800-53 SR-4, SI-7). To update, take the new release's
# helm-<version>-linux-amd64.tar.gz.sha256sum from https://get.helm.sh.
set -euo pipefail

HELM_VERSION=v4.3.2
HELM_SHA256=d1c0278d46beab79582d7e50f5b3dc206944ba8e577cde618513fd07daa53983

dir=${1:?usage: $0 DIR}
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] \
  || { echo "the pinned checksum is for linux-amd64 only" >&2; exit 1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -sSfL --proto '=https' -o "$tmp/helm.tgz" "https://get.helm.sh/helm-$HELM_VERSION-linux-amd64.tar.gz"
echo "$HELM_SHA256  $tmp/helm.tgz" | sha256sum -c - >&2
mkdir -p "$dir"
tar -xzf "$tmp/helm.tgz" -C "$dir" --strip-components=1 linux-amd64/helm
"$dir/helm" version >&2
echo "$dir"
