#!/usr/bin/env bash
# The fips-nginx-ingress Helm chart (charts/fips-nginx-ingress): version
# mapping, checks and packaging, shared by build.yml (the chart check on every
# run, the chart job after a publish) and anyone checking the chart locally.
# See docs/chart.md.
#
#   scripts/chart.sh version BUILD_TAG       print the chart version for a build
#   scripts/chart.sh check [BUILD_TAG]       verify the vendored F5 chart, lint, render
#   scripts/chart.sh package BUILD_TAG DIR   check, then package into DIR
#
# BUILD_TAG is an image build tag without its variant suffix: YYYYMMDDHHMM-<commit>
# (build.yml's manifest job). HELM selects the helm binary (default: helm).
# Offline: the F5 chart is vendored, and nothing here touches the network
# (NIST SP 800-53 CM-14, SR-4: the dependency is pinned by digest).
set -euo pipefail

HELM=${HELM:-helm}
CHART=charts/fips-nginx-ingress
# F5's nginx-ingress chart, vendored in $CHART/charts. The digest is the one
# https://helm.nginx.com/stable/index.yaml lists for the version; update both
# together (docs/chart.md, "Upgrading F5's chart").
NGINX_INGRESS_CHART_VERSION=2.7.3
NGINX_INGRESS_CHART_SHA256=41a46244e6fef7177bc18f9153f407309c58ce713f6945f6b5d20bedf0752549
# Image tag suffix the chart deploys by default. Since #38 every image uses the
# validated OpenSSL 3.5.9 FIPS provider (CMVP #5586, post-quantum included) and
# the -pqc tags are gone, so the default is no suffix. FLAVOR=-pqc only for a
# build from before #38.
FLAVOR=${FLAVOR-}
# The values.yaml line the package step fills with the image tag.
TAG_MARKER='# chart.sh: image tag'

cd "$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Build tags are YYYYMMDDHHMM-<commit> (UTC). The chart version is F5's chart
# version with the build time as a numeric prerelease: 2.7.3-fips.202612041546.
# Numeric prerelease identifiers compare as numbers, so a later build always
# gets a higher version, and an F5 upgrade (2.7.4-fips.*) sorts above every
# 2.7.3 build. No "+" build metadata: OCI tags can't carry it and SemVer
# ordering ignores it.
chart_version() {
  local tag=$1
  [[ "$tag" =~ ^([0-9]{12})-[0-9a-f]{7}$ ]] \
    || { echo "$tag isn't a build tag YYYYMMDDHHMM-<commit> (e.g. 202612041546-2d785da)" >&2; return 1; }
  printf '%s-fips.%s\n' "$NGINX_INGRESS_CHART_VERSION" "${BASH_REMATCH[1]}"
}

sha256() {
  if command -v sha256sum > /dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1
}

# The vendored archive must be the pinned one, and Chart.yaml/Chart.lock must
# ask for the same version (helm lint then confirms the lock matches).
verify_dependency() {
  local archive="$CHART/charts/nginx-ingress-$NGINX_INGRESS_CHART_VERSION.tgz" actual
  [ -f "$archive" ] || { echo "missing $archive (docs/chart.md)" >&2; return 1; }
  actual=$(sha256 "$archive")
  [ "$actual" = "$NGINX_INGRESS_CHART_SHA256" ] \
    || { echo "$archive: sha256 $actual, expected $NGINX_INGRESS_CHART_SHA256" >&2; return 1; }
  grep -q "^    version: $NGINX_INGRESS_CHART_VERSION\$" "$CHART/Chart.yaml" \
    || { echo "$CHART/Chart.yaml doesn't depend on nginx-ingress $NGINX_INGRESS_CHART_VERSION" >&2; return 1; }
  grep -q "^  version: $NGINX_INGRESS_CHART_VERSION\$" "$CHART/Chart.lock" \
    || { echo "$CHART/Chart.lock isn't locked to nginx-ingress $NGINX_INGRESS_CHART_VERSION" >&2; return 1; }
  [ "$(find "$CHART/charts" -type f | wc -l)" -eq 1 ] \
    || { echo "$CHART/charts must hold only the pinned archive" >&2; return 1; }
}

# The Deployment's selector and pod template labels must stay F5's two
# selector labels: a selector change can't be applied to a running Deployment,
# and extra pod template labels roll every pod. Catches an F5 upgrade that
# changes them.
check_selector() {
  local rendered=$1 block
  block=$(awk '
    /^kind: Deployment$/ { d = 1 }
    d && /^  selector:$/ { s = 1; next }
    s && /^    matchLabels:$/ { next }
    s && /^      / { print; next }
    s { exit }
  ' "$rendered")
  [ "$block" = $'      app.kubernetes.io/name: nginx-ingress\n      app.kubernetes.io/instance: nginx-ingress' ] \
    || { printf 'unexpected Deployment selector:\n%s\n' "$block" >&2; return 1; }
}

# Lint, then render with production's values: values.yaml is prod's defaults,
# and the image tag is the build's.
check() {
  local tag=${1:-000000000000-0000000} rendered=$TMP/rendered.yaml
  chart_version "$tag" > /dev/null
  verify_dependency
  "$HELM" lint --strict "$CHART" --set "nginx-ingress.controller.image.tag=$tag$FLAVOR"
  "$HELM" template nginx-ingress "$CHART" --namespace infrastructure --include-crds \
    --set "nginx-ingress.controller.image.tag=$tag$FLAVOR" > "$rendered"
  check_selector "$rendered"
  grep -q "image: ghcr.io/worlddrknss/debian-fips-nginx-ingress:$tag$FLAVOR\$" "$rendered" \
    || { echo "the rendered Deployment doesn't run debian-fips-nginx-ingress:$tag$FLAVOR" >&2; return 1; }
  grep -q '^kind: CiliumNetworkPolicy$' "$rendered" \
    || { echo "the CiliumNetworkPolicy isn't rendered" >&2; return 1; }
  echo "rendered $CHART with prod's values (image $tag$FLAVOR, F5 chart $NGINX_INGRESS_CHART_VERSION)"
}

# Packages a copy of the chart whose default image tag is the build's, so the
# published chart deploys that build without any values.
package() {
  local tag=$1 dir=$2 version work=$TMP/package
  version=$(chart_version "$tag")
  check "$tag"
  mkdir -p "$work"
  cp -R "$CHART" "$work/"
  sed "s|^      tag: \"\" $TAG_MARKER\$|      tag: \"$tag$FLAVOR\" $TAG_MARKER|" \
    "$CHART/values.yaml" > "$work/fips-nginx-ingress/values.yaml"
  [ "$(grep -c "^      tag: \"$tag$FLAVOR\" $TAG_MARKER\$" "$work/fips-nginx-ingress/values.yaml")" -eq 1 ] \
    || { echo "couldn't set the image tag in values.yaml (line '$TAG_MARKER')" >&2; return 1; }
  mkdir -p "$dir"
  "$HELM" package "$work/fips-nginx-ingress" --version "$version" --app-version "$tag$FLAVOR" \
    --destination "$dir"
}

cmd=${1:-}
case "$cmd" in
  version)
    chart_version "${2:?usage: $0 version BUILD_TAG}"
    ;;
  check)
    check "${2:-}"
    ;;
  package)
    package "${2:?usage: $0 package BUILD_TAG DIR}" "${3:?usage: $0 package BUILD_TAG DIR}"
    ;;
  *)
    sed -n '2,15p' "$0" >&2
    exit 2
    ;;
esac
