#!/bin/sh
# Verifies the backup image's tools. Run inside the image:
#   docker run --rm -v "$PWD/tests:/tests:ro" <image> /tests/backup.sh
set -eu

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $*"; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

for tool in bash sh awk sed grep find sort du date gzip age age-keygen rclone \
            pg_dump pg_dumpall pg_restore psql; do
  command -v "$tool" >/dev/null 2>&1 || fail "$tool is missing"
done
pass "shell, coreutils, gzip, age, rclone and the PostgreSQL client are present"

[ "$(readlink -f "$(command -v sh)")" = "$(readlink -f "$(command -v bash)")" ] \
  || fail "/bin/sh is not bash"
bash -o pipefail -c 'false | true' && fail "bash pipefail does not work"
pass "/bin/sh is bash, with pipefail"

[ -z "${GODEBUG:-}" ] || fail "GODEBUG is '$GODEBUG'; age's X25519 is refused under fips140=only"
pass "GODEBUG is cleared for age and rclone"

age-keygen -o "$tmp/key" 2>/dev/null
recipient="$(age-keygen -y "$tmp/key")"
head -c 100000 /dev/urandom > "$tmp/plain"
gzip -c "$tmp/plain" | age -r "$recipient" > "$tmp/plain.gz.age"
age -d -i "$tmp/key" "$tmp/plain.gz.age" | gunzip | cmp -s - "$tmp/plain" \
  || fail "age + gzip round trip"
pass "age $(age --version) encrypts and decrypts (with gzip)"

mkdir -p "$tmp/src/a" "$tmp/dst"
echo one > "$tmp/src/a/one"
RCLONE_CONFIG=/dev/null rclone copy "$tmp/src" "$tmp/dst" --backup-dir "$tmp/trash" 2>/dev/null \
  && [ -f "$tmp/dst/a/one" ] || fail "rclone copy"
pass "$(rclone version | sed -n 1p) copies files"

major="$(pg_dump --version | sed -E 's/.* ([0-9]+)\.[0-9]+.*/\1/')"
[ -n "$major" ] || fail "pg_dump version"
for tool in pg_dumpall pg_restore psql; do
  "$tool" --version | grep -q " $major\." || fail "$tool is not PostgreSQL $major"
done
pass "PostgreSQL $major client tools ($(pg_dump --version | awk '{print $3}'))"

echo "All backup image checks passed."
