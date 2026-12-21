# syntax=docker/dockerfile:1

# Bun on the FIPS base images, published as debian-fipsbase-bun: the base is
# FIPS-configured, Bun itself is not.
#
# NOT A FIPS RUNTIME. Bun statically links BoringSSL, which is not FIPS
# validated and ignores the system OpenSSL configuration. Crypto that Bun
# performs (TLS, fetch over HTTPS, node:crypto, WebCrypto) is outside the FIPS
# boundary, and the 256-bit TLS policy does not apply to it. Everything else
# in the image that uses the system OpenSSL is still FIPS-enforced.
#
# Targets:
#   runtime  Distroless base + bun. No shell or apt. Published as latest.
#   dev      Dev base + bun. Published as latest-dev.
#   test     runtime + busybox + openssl CLI for the test suite. Not published.

ARG BASE_IMAGE=debian-fips-base:latest
ARG BASE_DEV_IMAGE=debian-fips-base:latest-dev
ARG BASE_TEST_IMAGE=debian-fips-base:test
ARG DEBIAN_IMAGE=debian:trixie-slim@sha256:faa19aad47c2bab02ff384beff2e98af8a452d6a089015a639b502e123d48979

# ---------------------------------------------------------------------------
# Download and verify the Bun release binary.
# ---------------------------------------------------------------------------
FROM ${DEBIAN_IMAGE} AS bun-download

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG BUN_VERSION=1.5.0
ARG TARGETARCH

RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates curl unzip \
 && rm -rf /var/lib/apt/lists/*

RUN case "${TARGETARCH}" in \
      amd64) bun_arch=x64 ;; \
      arm64) bun_arch=aarch64 ;; \
      *) echo "Unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac \
 && case "${BUN_VERSION}-${bun_arch}" in \
      1.5.0-x64) sha256=a88270d43012c3dd0bf41f1977af753851c383b179c889ae1dba822c43533b8e ;; \
      1.5.0-aarch64) sha256=24f0230bcb70747cf48920197a22ba4e057d67636381a3a764b6a77f7062f159 ;; \
      *) echo "Unsupported BUN_VERSION/arch: ${BUN_VERSION}/${bun_arch}" >&2; exit 1 ;; \
    esac \
 && case "${BUN_VERSION}" in \
      1.5.0) license_sha256=16f24303cf09bbea532339982d76693e126fc8baa86238279419fa86926eb1ff ;; \
      *) echo "No pinned LICENSE.md checksum for BUN_VERSION ${BUN_VERSION}" >&2; exit 1 ;; \
    esac \
 && curl -fsSLo /tmp/bun.zip \
      "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/bun-linux-${bun_arch}.zip" \
 && echo "${sha256}  /tmp/bun.zip" | sha256sum -c - \
 && unzip -j /tmp/bun.zip '*/bun' -d /out \
 && chmod 0755 /out/bun \
 && ln -s bun /out/bunx \
 && ln -s bun /out/node \
 && mkdir -p /doc \
 && curl -fsSLo /doc/LICENSE.md \
      "https://raw.githubusercontent.com/oven-sh/bun/bun-v${BUN_VERSION}/LICENSE.md" \
 && echo "${license_sha256}  /doc/LICENSE.md" | sha256sum -c -
# LICENSE.md carries Bun's MIT license and the LGPL-2 notices for the
# JavaScriptCore/WebKit code Bun links statically, which redistribution needs.
#
# `node` is a symlink to bun, as in the official oven/bun images: invoked as
# node, Bun runs in Node.js compatibility mode, so npm packages' launchers
# (#!/usr/bin/env node, e.g. node_modules/.bin/prisma) work unchanged.

# ---------------------------------------------------------------------------
# dev: bun on the dev base.
# ---------------------------------------------------------------------------
FROM ${BASE_DEV_IMAGE} AS dev

ARG BUN_VERSION=1.5.0

LABEL org.opencontainers.image.title="debian-fipsbase-bun" \
      org.opencontainers.image.description="Bun ${BUN_VERSION} on the FIPS base image (dev variant: shell and apt). Bun's own crypto (BoringSSL) is NOT FIPS validated." \
      fips.bun.crypto="not-validated"

COPY --from=bun-download /out/ /usr/local/bin/
COPY --from=bun-download /doc/LICENSE.md /usr/local/share/doc/bun/LICENSE.md

# ---------------------------------------------------------------------------
# runtime: distroless. Bun only needs glibc, which the base already has.
# ---------------------------------------------------------------------------
FROM ${BASE_DEV_IMAGE} AS env-binary

# Just /usr/bin/env from coreutils (not a shell), so #!/usr/bin/env node
# launchers resolve in the distroless image. coreutils' copyright file comes
# along for redistribution.
RUN mkdir -p /out/usr/bin /out/usr/share/doc/coreutils \
 && cp -a /usr/bin/env /out/usr/bin/env \
 && cp -a /usr/share/doc/coreutils/copyright /out/usr/share/doc/coreutils/copyright

FROM ${BASE_IMAGE} AS runtime

ARG BUN_VERSION=1.5.0

LABEL org.opencontainers.image.title="debian-fipsbase-bun" \
      org.opencontainers.image.description="Distroless Bun ${BUN_VERSION} on the FIPS base image. Bun's own crypto (BoringSSL) is NOT FIPS validated." \
      fips.bun.crypto="not-validated"

COPY --from=bun-download /out/ /usr/local/bin/
COPY --from=bun-download /doc/LICENSE.md /usr/local/share/doc/bun/LICENSE.md
COPY --from=env-binary /out/ /

CMD ["bun"]

# ---------------------------------------------------------------------------
# test: runtime + busybox + openssl CLI. Never published.
# ---------------------------------------------------------------------------
FROM ${BASE_TEST_IMAGE} AS test-tools

FROM runtime AS test

COPY --from=test-tools /bin/busybox /bin/busybox
COPY --from=test-tools /usr/bin/openssl /usr/bin/openssl

USER 0
RUN ["/bin/busybox", "--install", "-s", "/bin"]
USER 65532:65532

# ---------------------------------------------------------------------------
# Default target for a plain `docker build`: the distroless runtime.
# ---------------------------------------------------------------------------
FROM runtime
