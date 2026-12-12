#!/usr/bin/env bash
# Bumps pinned upstream versions and their checksums.
#
#   scripts/update-pins.sh [summary-file]
#
# Checks the Debian base digest, Node.js (same major), npm (same major), Go
# (same minor), Bun, .NET (same channel), the Bouncy Castle TLS/util jars
# (same minor), the NGINX Ingress Controller (same major, with the NGINX
# version that release builds with) and rclone (backup image) against upstream, computes checksums from the official release
# files, and rewrites docker-bake.hcl and the Dockerfiles. Prints a Markdown
# list of changes (also written to summary-file when given). A check whose
# upstream fails keeps its pins; the rest still update (see run_check).
#
# Deliberately never touched: the OpenSSL FIPS provider versions and bc-fips.
# Those are fixed by their CMVP certificates, so changing them is a
# compliance decision, not an update. Python and OpenJDK come from Debian and
# update through apt on every weekly build.
set -euo pipefail

cd "$(dirname "$0")/.."
summary="${1:-/dev/null}"
changes="$(mktemp)"
skipped=()

# changed TEXT: records one line of the change summary.
changed() { echo "$1" >>"$changes"; }

# run_check NAME FUNCTION: runs one upstream check in a subshell. If it fails
# (an upstream outage or rate limit after the retries), its partial edits are
# undone, the other pins still update, and the check is listed as skipped.
# SKIPPED_FILE, when set, receives the skipped names so CI can fail after the
# pull request is opened.
run_check() {
  local before rc
  before="$(mktemp)"
  git diff --binary >"$before"
  set +e
  (set -e; "$2")
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    git checkout -- .
    [ ! -s "$before" ] || git apply "$before"
    echo "update-pins: skipped $1 (exit $rc); its pins are unchanged" >&2
    skipped+=("$1")
  fi
}

# bake_var NAME: current default of a docker-bake.hcl variable.
bake_var() {
  awk -v name="$1" '
    $0 ~ "^variable \"" name "\"" { found = 1 }
    found && /default/ { gsub(/.*= *"|".*/, ""); print; exit }
  ' docker-bake.hcl
}

# replace_version OLD NEW FILE...: replaces a version string in the files.
replace_version() {
  local old="$1" new="$2"
  shift 2
  sed -i "s/$(printf '%s' "$old" | sed 's/\./\\./g')/$new/g" "$@"
}

# set_checksum FILE LABEL VALUE: rewrites the checksum on a `LABEL) x=...` line.
set_checksum() {
  local label
  [ -n "$3" ] && [ "$3" != "null" ] || { echo "update-pins: no checksum found for $2 in $1" >&2; exit 1; }
  label="$(printf '%s' "$2" | sed 's/\./\\./g')"
  sed -i -E "s/^( *${label}\) [a-z_0-9]+=)[0-9a-f]+/\1$3/" "$1"
}

# Retries transient failures and rate limits (curl retries 429 and 5xx).
# Names the URL when a request still fails.
curl() {
  command curl --retry 4 --retry-delay 15 "$@" && return
  local rc=$?
  echo "update-pins: request failed: ${*: -1}" >&2
  return "$rc"
}

# github_api PATH: a GitHub REST call, authenticated when GH_TOKEN is set.
# Anonymous calls from shared Actions runners hit GitHub's rate limit.
github_api() {
  local auth=()
  [ -z "${GH_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $GH_TOKEN")
  curl -fsSL ${auth[@]+"${auth[@]}"} "https://api.github.com/$1"
}

sha256_of() { curl -fsSL "$1" | sha256sum | cut -d' ' -f1; }

# --- Debian base digest -----------------------------------------------------
check_1() {
  current="$(grep -oE 'debian:trixie-slim@sha256:[0-9a-f]{64}' docker-bake.hcl | head -n1)"
  # manifest_digest URL [curl args]: the index digest a registry reports.
  manifest_digest() {
    local url="$1"
    shift
    curl -fsSI "$@" \
      -H "Accept: application/vnd.oci.image.index.v1+json" \
      -H "Accept: application/vnd.docker.distribution.manifest.list.v2+json" \
      "$url" | awk -F': ' 'tolower($1) == "docker-content-digest" {print $2}' | tr -d '\r'
  }
  # Docker Hub rate-limits anonymous requests from shared Actions runners, so
  # this asks Google's Docker Hub mirror first (same content-addressed digest)
  # and Docker Hub only if the mirror fails.
  digest="$(manifest_digest https://mirror.gcr.io/v2/library/debian/manifests/trixie-slim || true)"
  if [ -z "$digest" ]; then
    token="$(curl -fsSL "https://auth.docker.io/token?service=registry.docker.io&scope=repository:library/debian:pull" | jq -r .token)"
    digest="$(manifest_digest https://registry-1.docker.io/v2/library/debian/manifests/trixie-slim \
      -H "Authorization: Bearer $token")"
  fi
  [[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "update-pins: no Debian digest" >&2; exit 1; }
  latest="debian:trixie-slim@$digest"
  if [ "$current" != "$latest" ]; then
    grep -rlF "$current" docker-bake.hcl images | xargs sed -i "s|$current|$latest|g"
    changed "Debian \`trixie-slim\` → \`${digest:0:19}\`"
  fi
}
run_check "Debian digest" check_1

# --- Node.js (same major) and npm (same major) ------------------------------
check_2() {
  current="$(bake_var NODE_VERSION)"
  latest="$(curl -fsSL https://nodejs.org/dist/index.json \
    | jq -r --arg major "v${current%%.*}." '[.[] | select(.version | startswith($major))][0].version' | sed 's/^v//')"
  if [ "$current" != "$latest" ]; then
    sums="$(curl -fsSL "https://nodejs.org/dist/v$latest/SHASUMS256.txt")"
    replace_version "$current" "$latest" docker-bake.hcl images/node/Dockerfile
    for arch in x64 arm64; do
      set_checksum images/node/Dockerfile "$latest-$arch" \
        "$(echo "$sums" | awk -v f="node-v$latest-linux-$arch.tar.xz" '$2 == f {print $1}')"
    done
    changed "Node.js $current → $latest"
  fi

  current="$(bake_var NPM_VERSION)"
  latest="$(curl -fsSL https://registry.npmjs.org/npm \
    | jq -r --arg major "${current%%.*}" '[.versions | keys[] | select(test("^" + $major + "\\.[0-9]+\\.[0-9]+$"))]
        | sort_by(split(".") | map(tonumber)) | last')"
  if [ "$current" != "$latest" ]; then
    replace_version "$current" "$latest" docker-bake.hcl images/node/Dockerfile
    changed "npm $current → $latest"
  fi
}
run_check "Node.js and npm" check_2

# --- Go (same minor) --------------------------------------------------------
check_3() {
  current="$(bake_var GO_VERSION)"
  minor="${current%.*}"
  release="$(curl -fsSL 'https://go.dev/dl/?mode=json&include=all' \
    | jq -c --arg minor "go$minor." '[.[] | select(.stable and (.version | startswith($minor)))][0]')"
  latest="$(echo "$release" | jq -r '.version' | sed 's/^go//')"
  if [ -n "$latest" ] && [ "$current" != "$latest" ]; then
    replace_version "$current" "$latest" docker-bake.hcl images/go/Dockerfile Makefile
    for arch in amd64 arm64; do
      set_checksum images/go/Dockerfile "$latest-$arch" \
        "$(echo "$release" | jq -r --arg a "$arch" '.files[] | select(.os == "linux" and .arch == $a and .kind == "archive") | .sha256')"
    done
    changed "Go $current → $latest"
  fi
}
run_check "Go" check_3

# --- Bun ---------------------------------------------------------------------
check_4() {
  current="$(bake_var BUN_VERSION)"
  latest="$(github_api repos/oven-sh/bun/releases/latest | jq -r .tag_name | sed 's/^bun-v//')"
  if [ "$current" != "$latest" ]; then
    sums="$(curl -fsSL "https://github.com/oven-sh/bun/releases/download/bun-v$latest/SHASUMS256.txt")"
    replace_version "$current" "$latest" docker-bake.hcl images/bun/Dockerfile
    for arch in x64 aarch64; do
      set_checksum images/bun/Dockerfile "$latest-$arch" \
        "$(echo "$sums" | awk -v f="bun-linux-$arch.zip" '$2 == f {print $1}')"
    done
    set_checksum images/bun/Dockerfile "$latest" \
      "$(sha256_of "https://raw.githubusercontent.com/oven-sh/bun/bun-v$latest/LICENSE.md")"
    changed "Bun $current → $latest"
  fi
}
run_check "Bun" check_4

# --- .NET (same channel) -----------------------------------------------------
check_5() {
  current="$(bake_var DOTNET_VERSION)"
  current_sdk="$(bake_var DOTNET_SDK_VERSION)"
  release="$(curl -fsSL "https://builds.dotnet.microsoft.com/dotnet/release-metadata/${current%.*}/releases.json" | jq -c '.releases[0]')"
  latest="$(echo "$release" | jq -r '."aspnetcore-runtime".version')"
  latest_sdk="$(echo "$release" | jq -r '.sdk.version')"
  if [ "$current" != "$latest" ] || [ "$current_sdk" != "$latest_sdk" ]; then
    replace_version "$current_sdk" "$latest_sdk" docker-bake.hcl images/dotnet/Dockerfile
    replace_version "$current" "$latest" docker-bake.hcl images/dotnet/Dockerfile
    for rid in x64 arm64; do
      set_checksum images/dotnet/Dockerfile "$latest-$rid" \
        "$(echo "$release" | jq -r --arg f "/aspnetcore-runtime-$latest-linux-$rid.tar.gz" '."aspnetcore-runtime".files[] | select(.url | endswith($f)) | .hash')"
      set_checksum images/dotnet/Dockerfile "$latest_sdk-$rid" \
        "$(echo "$release" | jq -r --arg f "/dotnet-sdk-$latest_sdk-linux-$rid.tar.gz" '.sdk.files[] | select(.url | endswith($f)) | .hash')"
    done
    changed ".NET $current → $latest (SDK $current_sdk → $latest_sdk)"
  fi
}
run_check ".NET" check_5

# --- Bouncy Castle TLS and util jars (same minor; bc-fips never) -------------
# Google's Maven Central mirror: repo1.maven.org rate-limits shared runners
# (429). The jars are byte-identical, so the checksums match the Dockerfile's
# download from repo1.
MAVEN=https://maven-central.storage-download.googleapis.com/maven2
check_6() {
  for artifact in bctls-fips bcutil-fips; do
    var="$(echo "$artifact" | tr 'a-z-' 'A-Z_')_VERSION"
    current="$(grep -oE "^ARG ${var}=[0-9.]+" images/java/Dockerfile | cut -d= -f2)"
    latest="$(curl -fsSL "$MAVEN/org/bouncycastle/$artifact/maven-metadata.xml" \
      | grep -oE "<version>${current%.*}\.[0-9]+</version>" | sed -E 's/<\/?version>//g' | sort -V | tail -n1)"
    if [ -n "$latest" ] && [ "$current" != "$latest" ]; then
      sed -i "s/^ARG ${var}=${current}$/ARG ${var}=${latest}/" images/java/Dockerfile
      replace_version "$current) " "$latest) " images/java/Dockerfile
      set_checksum images/java/Dockerfile "$latest" \
        "$(sha256_of "$MAVEN/org/bouncycastle/$artifact/$latest/$artifact-$latest.jar")"
      changed "$artifact $current → $latest"
    fi
  done
}
run_check "Bouncy Castle" check_6

# --- NGINX Ingress Controller (same major) and its NGINX version ------------
check_7() {
  # The build fails if nginx.tmpl.patch no longer applies, and the test suite
  # checks the TLS policy, so a release that needs the patch reworked stops at
  # the pull request.
  current="$(bake_var NIC_VERSION)"
  current_nginx="$(bake_var NGINX_VERSION)"
  latest="$(github_api repos/nginx/kubernetes-ingress/releases/latest \
    | jq -r .tag_name | sed 's/^v//')"
  if [ "${latest%%.*}" = "${current%%.*}" ] && [ "$current" != "$latest" ]; then
    latest_nginx="$(curl -fsSL "https://raw.githubusercontent.com/nginx/kubernetes-ingress/v$latest/build/Dockerfile" \
      | grep -oE '^ARG NGINX_OSS_VERSION=[0-9.]+' | cut -d= -f2)"
    [ -n "$latest_nginx" ] || { echo "update-pins: no NGINX version in NIC $latest" >&2; exit 1; }
    replace_version "$current" "$latest" docker-bake.hcl images/nginx-ingress/Dockerfile
    set_checksum images/nginx-ingress/Dockerfile "$latest" \
      "$(sha256_of "https://github.com/nginx/kubernetes-ingress/archive/refs/tags/v$latest.tar.gz")"
    if [ "$current_nginx" != "$latest_nginx" ]; then
      replace_version "$current_nginx" "$latest_nginx" docker-bake.hcl images/nginx-ingress/Dockerfile
    fi
    changed "NGINX Ingress Controller $current → $latest (NGINX $current_nginx → $latest_nginx)"
  fi
}
run_check "NGINX Ingress Controller" check_7

# --- rclone (backup image) ---------------------------------------------------
check_8() {
  # Checksums from the release's SHA256SUMS; COPYING is pinned too.
  current="$(bake_var RCLONE_VERSION)"
  latest="$(github_api repos/rclone/rclone/releases/latest | jq -r .tag_name | sed 's/^v//')"
  if [ -n "$latest" ] && [ "$latest" != null ] && [ "$current" != "$latest" ]; then
    sums="$(curl -fsSL "https://github.com/rclone/rclone/releases/download/v$latest/SHA256SUMS")"
    replace_version "$current" "$latest" docker-bake.hcl images/backup/Dockerfile
    for arch in amd64 arm64; do
      set_checksum images/backup/Dockerfile "$latest-$arch" \
        "$(echo "$sums" | awk -v f="rclone-v$latest-linux-$arch.zip" '$2 == f {print $1}')"
    done
    set_checksum images/backup/Dockerfile "$latest" \
      "$(sha256_of "https://raw.githubusercontent.com/rclone/rclone/v$latest/COPYING")"
    changed "rclone $current → $latest"
  fi
}
run_check "rclone" check_8

{
  if [ -s "$changes" ]; then sed 's/^/- /' "$changes"; else echo "All pins are current."; fi
  if [ "${#skipped[@]}" -gt 0 ]; then
    list="$(IFS=,; echo "${skipped[*]}")"
    echo
    echo "Not checked this run (upstream failed): ${list//,/, }."
  fi
} | tee "$summary"
if [ "${#skipped[@]}" -gt 0 ] && [ -n "${SKIPPED_FILE:-}" ]; then
  printf '%s\n' "${skipped[@]}" >"$SKIPPED_FILE"
fi
