# syntax=docker/dockerfile:1

# Backup tools on the FIPS base images, published as debian-fipsbase-backup:
# the base is FIPS-configured, the backup tools' own crypto is not.
#
# For backup CronJobs (Postgres dumps, object storage copies, off-site sync):
#   rclone   upstream release binary, pinned by version and SHA-256 (Debian's
#            1.60 is years behind upstream).
#   age      Debian package (security updates arrive through apt).
#   pg_dump, pg_dumpall, pg_restore, psql
#            Debian's postgresql-client-<major>, linked against the system
#            libpq and OpenSSL, so their TLS and SCRAM run in the FIPS
#            provider. POSTGRES_MAJOR must match the server's major version.
#   bash (also /bin/sh), coreutils, findutils, grep, sed, mawk, gzip.
#
# NOT A FIPS RUNTIME FOR age OR rclone. age uses X25519, ChaCha20-Poly1305
# and scrypt, none of which are FIPS approved, and rclone is a Go binary that
# isn't built with GOFIPS140. GODEBUG=fips140=only (set by the base) would make
# age's X25519 refuse to run, so this image clears GODEBUG. The system OpenSSL
# (libpq, anything else that uses it) is still FIPS-enforced.
#
# It has a shell on purpose (backup scripts run in it), so it is not
# distroless in the "no shell" sense; it is still assembled from Debian
# packages onto the distroless base, with no package manager, and runs as
# nonroot (65532) unless the pod says otherwise.
#
# Targets:
#   runtime  Distroless base + the tools above. Published as latest.
#   test     runtime + busybox + openssl CLI for the test suite. Not published.

ARG BASE_IMAGE=debian-fips-base:latest
ARG BASE_DEV_IMAGE=debian-fips-base:latest-dev
ARG BASE_TEST_IMAGE=debian-fips-base:test
ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0

# ---------------------------------------------------------------------------
# Download and verify the rclone release binary.
# ---------------------------------------------------------------------------
FROM ${DEBIAN_IMAGE} AS rclone-download

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# Not named RCLONE_VERSION: build args are in the environment of RUN steps,
# and rclone reads every RCLONE_* variable as a flag (--version).
ARG RCLONE_RELEASE=1.76.1
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip \
 && rm -rf /var/lib/apt/lists/*

# Checksums from the release's SHA256SUMS (identical on github.com and
# downloads.rclone.org); update-pins.sh rewrites them.
RUN case "${RCLONE_RELEASE}-${TARGETARCH}" in \
      1.76.1-amd64) sha256=76e009a1d5d9325eeec3f9e0f6140c48f7b06a8cc66cec4d8ce8f1024ffa6c31 ;; \
      1.76.1-arm64) sha256=3eef4b7ed3f71f9d8c37ab63939caafb35f61441819bb91c53b4ce5c1181c698 ;; \
      *) echo "Unsupported RCLONE_RELEASE/arch: ${RCLONE_RELEASE}/${TARGETARCH}" >&2; exit 1 ;; \
    esac \
 && case "${RCLONE_RELEASE}" in \
      1.76.1) license_sha256=8cd2e9e750b90a04b7d82dbbca3930c696ae0309d7c10464f90a44f45754cd04 ;; \
      *) echo "No pinned COPYING checksum for RCLONE_RELEASE ${RCLONE_RELEASE}" >&2; exit 1 ;; \
    esac \
 && curl -fsSLo /tmp/rclone.zip \
      "https://github.com/rclone/rclone/releases/download/v${RCLONE_RELEASE}/rclone-v${RCLONE_RELEASE}-linux-${TARGETARCH}.zip" \
 && echo "${sha256}  /tmp/rclone.zip" | sha256sum -c - \
 && unzip -j /tmp/rclone.zip '*/rclone' -d /out \
 && chmod 0755 /out/rclone \
 && mkdir -p /doc \
 && curl -fsSLo /doc/COPYING \
      "https://raw.githubusercontent.com/rclone/rclone/v${RCLONE_RELEASE}/COPYING" \
 && echo "${license_sha256}  /doc/COPYING" | sha256sum -c - \
 && [ "$(/out/rclone version | sed -n 1p)" = "rclone v${RCLONE_RELEASE}" ]

# ---------------------------------------------------------------------------
# rootfs: the Debian tools and the libraries they link.
# ---------------------------------------------------------------------------
FROM ${BASE_DEV_IMAGE} AS rootfs

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG POSTGRES_MAJOR=17

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      age bash coreutils findutils grep gzip mawk sed \
      "postgresql-client-${POSTGRES_MAJOR}" \
 && rm -rf /var/lib/apt/lists/*

# The tool packages plus every package that owns a shared library they link
# (found with ldd, so the closure can't drift from what the binaries need),
# minus what the distroless base already has. postgresql-client-common (the
# Perl pg_wrapper behind /usr/bin/pg_dump) is left out: the real binaries are
# linked into /usr/local/bin instead. awk is a Debian alternative, which
# install-packages doesn't copy, so it is linked to mawk here.
COPY --chmod=0755 images/backup/lib-packages.sh /usr/local/sbin/lib-packages

# The package lists are split into words on purpose.
# hadolint ignore=SC2086
RUN pgbin="/usr/lib/postgresql/${POSTGRES_MAJOR}/bin" \
 && tools="age bash coreutils findutils grep gzip mawk sed postgresql-client-${POSTGRES_MAJOR}" \
 && extra="$(lib-packages ${tools} | grep -vxE 'libc6|libgcc-s1|libssl3t64|zlib1g|libzstd1' | paste -sd' ' -)" \
 && echo "tools: ${tools}" \
 && echo "libraries: ${extra}" \
 && install-packages /rootfs ${tools} ${extra} \
 && mkdir -p /rootfs/usr/local/bin \
 && for b in pg_dump pg_dumpall pg_restore psql pg_isready; do \
      ln -s "${pgbin}/${b}" "/rootfs/usr/local/bin/${b}"; \
    done \
 && ln -sf bash /rootfs/usr/bin/sh \
 && ln -s mawk /rootfs/usr/bin/awk \
 && for l in /rootfs/usr/share/doc/*; do \
      [ ! -L "$l" ] || [ -e "/rootfs/usr/share/doc/$(readlink "$l")" ] \
        || { echo "dangling doc link: $l -> $(readlink "$l")" >&2; exit 1; }; \
    done

# ---------------------------------------------------------------------------
# runtime
# ---------------------------------------------------------------------------
FROM ${BASE_IMAGE} AS runtime

ARG RCLONE_RELEASE=1.76.1
ARG POSTGRES_MAJOR=17

LABEL org.opencontainers.image.title="debian-fipsbase-backup" \
      org.opencontainers.image.description="rclone ${RCLONE_RELEASE}, age and the PostgreSQL ${POSTGRES_MAJOR} client tools with a shell, on the FIPS base image. age and rclone use their own, non-validated crypto." \
      fips.backup.crypto="not-validated" \
      backup.rclone.version="${RCLONE_RELEASE}" \
      backup.postgres.major="${POSTGRES_MAJOR}"

COPY --from=rootfs /rootfs/ /
COPY --from=rclone-download /out/rclone /usr/local/bin/rclone
COPY --from=rclone-download /doc/COPYING /usr/local/share/doc/rclone/COPYING

# See the header: age's X25519 is refused under fips140=only.
ENV GODEBUG=

CMD ["bash"]

# ---------------------------------------------------------------------------
# test: runtime + busybox + openssl CLI. Never published.
# ---------------------------------------------------------------------------
FROM ${BASE_TEST_IMAGE} AS test-tools

FROM runtime AS test

COPY --from=test-tools /bin/busybox /bin/busybox
COPY --from=test-tools /usr/bin/openssl /usr/bin/openssl

USER 0
# Links only the applets the runtime doesn't already have.
RUN ["/bin/busybox", "sh", "-c", "for a in $(/bin/busybox --list); do [ -e /usr/bin/$a ] || [ -e /bin/$a ] || ln -s /bin/busybox /usr/bin/$a; done"]
USER 65532:65532

# ---------------------------------------------------------------------------
# Default target for a plain `docker build`: the runtime.
# ---------------------------------------------------------------------------
FROM runtime
