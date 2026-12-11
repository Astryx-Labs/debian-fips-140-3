# debian-fips-140-3

[![build](https://github.com/Astryx-Labs/debian-fips-140-3/actions/workflows/build.yml/badge.svg)](https://github.com/Astryx-Labs/debian-fips-140-3/actions/workflows/build.yml)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Astryx-Labs/debian-fips-140-3/badge)](https://scorecard.dev/viewer/?uri=github.com/Astryx-Labs/debian-fips-140-3)

Debian trixie container images for Go, Node.js, Python, .NET, Java and the F5 NGINX Ingress
Controller whose cryptography runs
through FIPS 140-3 validated modules. Each image is configured to reject non-approved
algorithms and allow only 256-bit TLS ciphers (the CJIS Security Policy minimum). Every
enforcement claim below is checked by the test suite on every build. Everything is built from
open-source components, and every image is published with an SBOM, a signed SLSA provenance
attestation and a cosign signature.

> [!IMPORTANT]
> **These images are not FIPS 140-3 certified, and nothing can make a container image
> certified.** CMVP certificates cover cryptographic *modules*. These images *use* validated
> modules, configured according to their security policies. Whether a system built on them is
> compliant depends on how you deploy and operate it (see [Limitations](#limitations)). This
> project isn't affiliated with or endorsed by NIST, the OpenSSL project, Debian, Bouncy Castle,
> Microsoft or the Go team, and it comes with no warranty (see [LICENSE](LICENSE)).

**Contents:** [Images](#images) · [Compliance](#compliance) · [Usage](#usage) ·
[Verifying an image](#verifying-an-image) · [What is enforced](#what-is-enforced) ·
[Limitations](#limitations) · [Image details](#image-details) ·
[Building and testing](#building-and-testing) · [Updates and CI](#updates-and-ci) ·
[License](#license)

## Images

| Image | Runtime | Cryptographic module | CMVP status |
| --- | --- | --- | --- |
| `debian-fips-base` | glibc + OpenSSL | OpenSSL FIPS provider 3.5.9 | Validated, [#5586](https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5586) |
| `debian-fips-node` | Node.js 24 | OpenSSL FIPS provider (from the base) | as base |
| `debian-fips-python` | Python 3.13 (Debian) | OpenSSL FIPS provider (from the base) | as base |
| `debian-fips-dotnet` | ASP.NET Core 10 / .NET 10 SDK | OpenSSL FIPS provider (from the base) | as base |
| `debian-fips-java` | OpenJDK 21 (Debian) | Bouncy Castle FIPS Java API (BC-FJA) 2.1.1 | Validated (interim), [#4943](https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/4943) |
| `debian-fips-go` | Go 1.27 toolchain | Go Cryptographic Module v1.0.0 | Validated, [#5247](https://csrc.nist.gov/projects/cryptographic-module-validation-program/certificate/5247) |
| `debian-fips-nginx-ingress` | F5 NGINX Ingress Controller 5.6 (NGINX OSS 1.31) | NGINX: OpenSSL FIPS provider (from the base); controller: Go Cryptographic Module | as base / #5247 |
| `debian-fipsbase-bun` | Bun | **None for Bun's own crypto** (BoringSSL, not validated) | n/a |
| `debian-fipsbase-backup` | rclone, age, PostgreSQL 17 client, bash | **None for age or rclone** (Go, not validated); `pg_dump`/`psql` use the base's OpenSSL FIPS provider | n/a / as base |

All images are published for `linux/amd64` and `linux/arm64` at
`ghcr.io/astryx-labs/<image>`. Images published before December 2026 at
`ghcr.io/worlddrknss/<image>` no longer receive updates; switch to the `astryx-labs` path.

### Tags

| Tag | Variant |
| --- | --- |
| `latest`, `<version>` | Distroless |
| `latest-dev`, `<version>-dev` | Dev |

Every tag uses the OpenSSL FIPS provider **3.5.9** (FIPS 140-3 validated, CMVP #5586), which
includes ML-KEM, ML-DSA, SLH-DSA and hybrid post-quantum TLS key exchange. The `-pqc` tags are
no longer published: their post-quantum algorithms are now in `latest`. Move `latest-pqc` to
`latest` and `latest-pqc-dev` to `latest-dev`.

Each build is also tagged `YYYYMMDDHHMM-<commit>` (UTC; plus the same suffixes), so you can pin
a build, and the tags sort in build order.
For production, pin by digest.

- **Distroless** images contain only what the runtime needs: glibc, OpenSSL and the FIPS
  provider, CA certificates, tzdata and the runtime. They have no shell, package manager or
  coreutils, and run as `nonroot` (UID/GID 65532).
- **Dev** images are Debian trixie-slim with the same FIPS configuration plus bash and apt, and
  the build tools for their language (npm, pip, the .NET SDK, the JDK). They run as root.

Approximate sizes (linux/arm64):

| Image | Distroless | Dev |
| --- | --- | --- |
| base | 16 MB | 108 MB |
| python | 44 MB | 158 MB |
| bun | 95 MB | 187 MB |
| backup | 126 MB (has a shell; no `-dev` variant) | n/a |
| node | 142 MB | 257 MB |
| dotnet | 176 MB | 818 MB (SDK) |
| java | 229 MB | 420 MB (JDK) |
| nginx-ingress | 131 MB | 343 MB (all modules) |
| go | use `debian-fips-base` (16 MB) | 346 MB (toolchain) |

## Compliance

What the images address, each backed by a test, a CI check or a published artifact. The full
mapping, with the evidence for every control, known exceptions and what's left to the deployer,
is in [docs/compliance.md](docs/compliance.md).

| Standard | Coverage in the images |
| --- | --- |
| FIPS 140-3 | Cryptography through CMVP-validated modules (OpenSSL #5586, Go #5247, Bouncy Castle #4943); non-approved algorithms refused; the OpenSSL provider is installed with the Approved-mode settings its Security Policy requires. |
| CJIS Security Policy | FIPS-validated crypto with 256-bit symmetric keys (AES-256-GCM only) for TLS. |
| NIST SP 800-52r2, 800-131A | TLS 1.2+ only; MD5, SHA-1 signatures and RSA below 2048 bits rejected. |
| NIST SP 800-190 | Distroless, non-root, no setuid files, pinned sources, vulnerability scanning with daily security rebuilds. |
| NIST SP 800-53 | SC-13 (crypto), CM-7 (least functionality), AC-6 (least privilege), RA-5 and SI-2 (scanning, flaw remediation), SR-3/SR-4 and SI-7 (supply chain, signatures). |
| NIST SP 800-218 (SSDF) | SBOMs, SLSA provenance, cosign signatures, OpenVEX for known findings. |
| CIS Docker Benchmark | Checked with Dockle on every build; findings on distroless images fail it. |

A container image can only cover part of these; the host, cluster and organization cover the
rest (see [docs/compliance.md](docs/compliance.md#deployer-responsibilities) and
[Limitations](#limitations)).

## Usage

Build in a `-dev` image, ship on distroless:

```dockerfile
FROM ghcr.io/astryx-labs/debian-fips-node:latest-dev AS build
WORKDIR /app
COPY . .
RUN npm ci && npm run build

FROM ghcr.io/astryx-labs/debian-fips-node:latest
COPY --from=build --chown=65532:65532 /app /app
CMD ["node", "/app/server.js"]
```

Distroless images have no shell, so `CMD` and `ENTRYPOINT` must use the exec (JSON) form, and
anything that needs `RUN` (creating users, changing permissions) happens in a `-dev` stage and is
copied in.

### Adding Debian packages to a distroless image

Some apps need system packages the distroless images leave out, such as fonts or `libstdc++`.
Every `-dev` image includes `install-packages`, the script that assembles the distroless images:
it copies the files of installed Debian packages into a directory, keeps their copyright files,
and records them in `/var/lib/dpkg/status.d/` so scanners and SBOMs still see them. Install the
packages in a `-dev` stage, collect them, and copy the result onto the distroless image:

```dockerfile
FROM ghcr.io/astryx-labs/debian-fips-node:latest-dev AS rootfs
RUN apt-get update \
 && apt-get install -y --no-install-recommends fontconfig fonts-dejavu-core \
 && install-packages /rootfs fontconfig fontconfig-config libfontconfig1 fonts-dejavu-core

FROM ghcr.io/astryx-labs/debian-fips-node:latest
COPY --from=rootfs /rootfs/ /
```

List every package the files need, including dependencies not already in the distroless image;
`install-packages` copies only the packages it's given.

## Verifying an image

```sh
# Build provenance, signed through GitHub's Sigstore instance
gh attestation verify oci://ghcr.io/astryx-labs/debian-fips-base:latest --owner Astryx-Labs

# Image signature (cosign keyless, logged in Sigstore's public transparency log)
cosign verify ghcr.io/astryx-labs/debian-fips-base:latest \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/Astryx-Labs/debian-fips-140-3/'

# SBOM (SPDX) attached at build time
docker buildx imagetools inspect ghcr.io/astryx-labs/debian-fips-base:latest \
  --format '{{ json (index .SBOM "linux/amd64").SPDX }}'

# Which FIPS module an image uses
docker inspect ghcr.io/astryx-labs/debian-fips-base:latest --format '{{ json .Config.Labels }}'
```

Every published build also gets a [GitHub Release](https://github.com/Astryx-Labs/debian-fips-140-3/releases)
listing each image's digest and FIPS module, with SPDX SBOMs attached, each with a Sigstore
bundle (`<sbom>.sigstore.json`) to verify it with `cosign verify-blob`. The status of known
vulnerabilities that remain in an image is recorded as OpenVEX in [vex/](vex/).

For how the images map to NIST SP 800-53, 800-190, 800-52r2, 800-131A and 800-218 (and
CJIS), with the test or file behind each claim, see [docs/compliance.md](docs/compliance.md).

## What is enforced

Each item is checked by the [test suite](tests/) against both the distroless and dev variants.

| Image | Checks |
| --- | --- |
| base (and every image built on it) | Only the `fips` and `base` OpenSSL providers are loaded; the legacy provider isn't installed. MD5 and RSA-1024 are rejected. TLS 1.0/1.1 are refused; TLS allows only AES-256-GCM. Every Debian package ships its copyright file. `-dev` images include `install-packages`. The provider is 3.5.9 with the Security Policy's Approved-mode settings; TLS 1.2 without Extended Master Secret and standalone X25519 are refused. ML-DSA, ML-KEM and hybrid `SecP256r1MLKEM768` and `X25519MLKEM768` TLS work. |
| node | `crypto.getFips() === 1`. Node refuses to start if the provider can't load. MD5 and ChaCha20-Poly1305 are rejected. TLS negotiates AES-256 and refuses AES-128-only servers. |
| python | `hashlib`/`hmac` run in OpenSSL; MD5 and BLAKE2 are rejected for security use. `ssl` negotiates AES-256 and refuses AES-128-only servers. The `cryptography` wheel's bundled OpenSSL runs in FIPS mode. |
| dotnet | MD5, HMAC-MD5 and 3DES encryption are rejected. `SslStream` negotiates AES-256 and refuses AES-128-only servers. |
| java | The only providers are BCFIPS, BCJSSE and an entropy provider; BC is in approved-only mode. MD5, HMAC-MD5, SHA1PRNG and 3DES encryption are rejected. TLS (BCJSSE) negotiates AES-256 and refuses AES-128-only servers. |
| go | Binaries build with `GOFIPS140`, run in FIPS mode and reject MD5 on the distroless base. |
| nginx-ingress | NGINX runs on the system OpenSSL; the controller is built with `GOFIPS140`; every shipped module loads. Client TLS negotiates AES-256 and refuses AES-128-only clients; backend TLS refuses an AES-128-only upstream (502). Client TLS 1.3 negotiates hybrid `X25519MLKEM768`. NGINX binds port 80 as UID 101 with privileged ports restricted. |
| bun | `node` runs Bun in Node.js compatibility mode, and `#!/usr/bin/env node` launchers work (including distroless). Documents the boundary: `bun` still computes MD5 (see [bun](#bun)). |
| backup | bash (also `/bin/sh`, with `pipefail`), coreutils, gzip, age (encrypt/decrypt round trip), rclone and the PostgreSQL client tools of one major version; `GODEBUG` is cleared (see [backup](#backup)). |
| all distroless | No shell; runs as 65532. No setuid/setgid files, no world-writable paths, no `/etc/shadow`. |
| all images | [Dockle](scripts/dockle-images.sh) (CIS Docker Benchmark): any WARN or FATAL finding on a distroless image fails the build. |

## Limitations

Read these before relying on the images for compliance.

- **Only the cryptography each image routes through its module is covered.** Code can bypass it:
  Bun's BoringSSL, a Rust crate using `ring`, a Python package with its own crypto, and so on.
- **Randomness comes from the host kernel.** The OpenSSL provider, the Go module and the Java
  entropy provider all seed from the kernel, and a container can't turn on kernel FIPS mode
  (`/proc/sys/crypto/fips_enabled`). For strict deployments, run on FIPS-enabled hosts, such as
  FIPS node pools or a FIPS-validated host OS.
- **Operational environment.** Each CMVP certificate lists the platforms the module was tested
  on. Running on others relies on the CMVP rules for porting a module to a new environment,
  which is the operator's responsibility, not this project's.
- **The configuration can be undone.** Changing `OPENSSL_CONF`, `OPENSSL_MODULES`,
  `GODEBUG=fips140`, `JAVA_TOOL_OPTIONS` or `NODE_OPTIONS`, or loading OpenSSL's `default`
  provider in code, re-enables non-approved algorithms. Keep them as the images set them.
- **Go TLS doesn't follow the 256-bit policy.** Go ignores `openssl.cnf` and doesn't let you
  choose TLS 1.3 cipher suites, so a Go server negotiates AES-128 when a client offers it. For
  traffic that must use 256-bit keys, terminate TLS in a proxy or mesh, or limit the service to
  TLS 1.2 with AES-256 suites (which gives up TLS 1.3 and PQC key exchange).
- **Python:** `usedforsecurity=False` deliberately still allows non-approved hashes, since FIPS
  permits them for non-security uses. `python -S` and direct imports of the built-in hash
  modules (`_md5`, ...) bypass the enforcement.
- **Java:** every JVM prints `Picked up JAVA_TOOL_OPTIONS: ...` on stderr, because that is how
  the FIPS providers are loaded. JAAS, Kerberos and PKCS#11 aren't available, since their JDK
  providers are removed. SHA-1 signatures are rejected in TLS and certificate paths.
- **NGINX Ingress:** the controller's API-key authentication policy hashes keys with njs's
  built-in SHA-256, not the FIPS module. Setting `ssl-ciphers` in the controller's ConfigMap
  replaces the AES-256 default for client TLS 1.2, and backend TLS 1.2 is fixed to AES-256-GCM
  regardless of a policy's `ciphers`. The `-dev` variant's `xslt` module links `libgcrypt`, a
  non-validated library used only by EXSLT crypto functions; distroless leaves `xslt` out.
- **`-dev` images include apt**, which verifies repository signatures with `sqv` (nettle).
  That's crypto outside the FIPS boundary, used only when packages are installed. apt's TLS
  does run under the FIPS provider: over `https`, repositories whose Release files still list MD5
  checksums (nginx.org, for example) fail with `digital envelope routines::unsupported`, because
  apt's MD5 attempt is refused. Use such repositories over `http`, as Debian's own sources are;
  apt authenticates packages by the repository signature, not by TLS.

### CJIS

The images implement the CJIS Security Policy's cryptographic minimums for data in transit
(FIPS 140-3 validated modules, 256-bit symmetric keys) within the container, except as noted
above. Everything else CJIS requires is outside an image: validated crypto on every hop that
carries CJI (ingress, service mesh, databases, backups), AES-256 encryption at rest, MFA, audit
log retention, account lockout and the rest of the policy.

## Image details

### base

1. Every stage starts from `debian:trixie-slim`, pinned by digest. A builder stage downloads the
   OpenSSL release for the selected provider, checks its pinned SHA-256, and builds it with
   `./Configure enable-fips && make && make install_fips`, the steps the security policy
   requires. The build accepts only provider versions with an active CMVP certificate.
2. The `dev` stage keeps Debian's system OpenSSL (3.5.x) and installs `fips.so` into its module
   directory. OpenSSL supports a newer libcrypto loading an older validated provider, and the
   build fails if Debian's libcrypto is older than the provider.
3. [`openssl.cnf`](images/base/openssl.cnf) activates only the `fips` and `base` providers, sets
   `default_properties = fips=yes`, and sets the system TLS policy (TLS 1.2+, AES-256-GCM only,
   OpenSSL's default key exchange groups).
4. `fipsinstall -pedantic`, the installation the Security Policy specifies, sets the
   Approved-mode settings it requires (`security-checks`, `conditional-errors`,
   `drbg-no-trunc-md`, `tls1-prf-ems-check`), so the module rejects operations the policy
   doesn't approve, such as 3DES encryption, RSA PKCS#1 v1.5 padding, standalone X25519 and
   TLS 1.2 without Extended Master Secret. `-self_test_onload` makes it run its integrity check
   and self-tests every time it loads.
5. The legacy provider (`legacy.so`: MD4, RC4, DES, ...) is deleted, and a `dpkg` rule keeps
   package upgrades from restoring it.
6. `OPENSSL_CONF` and `OPENSSL_MODULES` are set, so software that bundles its own OpenSSL 3 (the
   official Node.js binaries, Python `cryptography` wheels) loads the same provider and policy.
   `GODEBUG=fips140=only` is set for Go binaries.
7. The distroless variant is assembled from the dev stage's patched packages by
   [`install-packages.sh`](images/rootfs/install-packages.sh). Each package is recorded in
   `/var/lib/dpkg/status.d/`, so scanners and SBOM tools still see Debian packages and versions,
   and keeps its copyright file. glibc's `gconv` modules (legacy iconv character sets, ~20 MB)
   are left out.

### node

The official Node.js release binary, pinned by checksum. Its bundled OpenSSL 3 loads the base
image's FIPS provider and policy through `OPENSSL_MODULES` and `OPENSSL_CONF`. Node.js sets its
own TLS cipher list, so the 256-bit policy is repeated in `NODE_OPTIONS`; keep these flags if you
set `NODE_OPTIONS`:

```sh
--tls-min-v1.2 --tls-cipher-list=TLS_AES_256_GCM_SHA384:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384
```

Distroless ships only `node`. npm (pinned to a patched npm 11) and corepack are in `-dev`. C
headers are left out; `node-gyp` downloads them when compiling native add-ons.

### python

Debian's `python3`, which links the system OpenSSL. On its own, CPython falls back to its
built-in (non-validated) hash implementations for any hash OpenSSL refuses, so `hashlib.md5()`
would still work. [`sitecustomize.py`](images/python/sitecustomize.py) closes that gap: security
use of `hashlib` and `hmac` goes through OpenSSL or raises `ValueError`. Distroless has no pip;
build a virtual environment in `-dev` and copy it (it uses `/usr/bin/python3`, which both
variants share).

### dotnet

The ASP.NET Core runtime (which includes the .NET runtime) and ICU in distroless, and the .NET
SDK in `-dev`, both pinned by SHA-512. On Linux, .NET performs its cryptography through the
system OpenSSL, so the provider and TLS policy apply directly. `ASPNETCORE_HTTP_PORTS=8080`,
since the image runs as `nonroot`. The SDK's telemetry is turned off.

### java

Debian's OpenJDK 21 (headless JRE in distroless, JDK in `-dev`). BC-FJA 2.1.1 is certified for
Java 8, 11, 17 and 21, so the image stays on 21. [`configure-fips.sh`](images/java/configure-fips.sh)
replaces the JDK's providers with:

1. `BCFIPS`, the certified module (`bc-fips` 2.1.1), in approved-only mode;
2. `BCJSSE`, Bouncy Castle's TLS provider, running on BCFIPS;
3. `FIPSEntropy`, a [small provider](images/java/entropy/fips/entropy/EntropyProvider.java)
   that supplies kernel entropy to BCFIPS. BC-FJA would otherwise take its entropy from the
   JDK's `SUN` provider, which also serves MD5 and other non-approved algorithms. This is the
   approach the Bouncy Castle maintainers suggest in
   [bc-java discussion #1910](https://github.com/bcgit/bc-java/discussions/1910).

The trust store is converted to BCFKS (`/etc/ssl/certs/java/cacerts.bcfks`, password
`changeit`, which protects only its integrity). All settings are applied through
`JAVA_TOOL_OPTIONS`.

### go

A Go toolchain image (one variant), downloaded and pinned by checksum. Go programs compile to
static binaries that need no Go runtime, so their distroless image is `debian-fips-base`:

```dockerfile
FROM ghcr.io/astryx-labs/debian-fips-go:latest AS build
WORKDIR /src
COPY . .
RUN go build -o /out/app .

FROM ghcr.io/astryx-labs/debian-fips-base:latest
COPY --from=build /out/app /app
CMD ["/app"]
```

The toolchain image sets
`GOFIPS140=certified`, so binaries build against the certified module snapshot (v1.0.0) and run
in FIPS mode, and `CGO_ENABLED=0`, so they're static. Copy them onto the distroless base, which
sets `GODEBUG=fips140=only`. `git` isn't included; modules come through `GOPROXY`.

### nginx-ingress

The [F5 NGINX Ingress Controller](https://github.com/nginx/kubernetes-ingress) (NGINX OSS),
built from its source release following upstream's Debian image, with these differences:

- The controller is compiled by `debian-fips-go`, so its TLS (to the Kubernetes API) uses the Go
  Cryptographic Module.
- NGINX comes from nginx.org's Debian packages (signing keys checked against their published
  fingerprints) and links Debian's OpenSSL, so client and backend TLS run through the base's FIPS
  provider, and negotiate hybrid ML-KEM key exchange (`X25519MLKEM768`) by default.
- [`nginx.tmpl.patch`](images/nginx-ingress/nginx.tmpl.patch) makes the main template default
  `ssl_ciphers` to AES-256-GCM (NGINX's own default allows AES-128 for TLS 1.2) and include
  [`fips-tls-policy.conf`](images/nginx-ingress/fips-tls-policy.conf), which holds backend TLS
  1.2 to AES-256-GCM. TLS 1.3 follows the system policy in both directions.
- The controller runs `nginx` (reload, quit) through `sh -c`; the build patches it to run the
  command directly, since the distroless image has no shell. The image runs from `/`, where the
  controller reads its templates, as upstream's does.
- NGINX Agent isn't included.

Distroless ships NGINX with the modules the controller loads (`njs`, `otel`, `acme`); `-dev` has
every upstream module. Both run as UID 101 like upstream, with `cap_net_bind_service` on NGINX
and the controller, so they bind ports 80 and 443 without root. Deploy with the upstream Helm
chart or manifests, overriding the image, or with
[`fips-nginx-ingress`](docs/chart.md), a signed Helm chart published with every build
(`oci://ghcr.io/astryx-labs/charts/fips-nginx-ingress`): F5's chart, unmodified, with this image
and the maintainer's production defaults. The maintainer runs the distroless variant as
the ingress of a production k3s cluster.

### bun

Published as `debian-fipsbase-bun` because **only the base is FIPS-configured, not Bun.** Bun
builds BoringSSL into its binary and ignores the system OpenSSL, so its TLS, `fetch`,
`node:crypto` and WebCrypto are outside the FIPS boundary, and the 256-bit TLS policy doesn't
apply to them. Use it for projects that run on Bun where that's acceptable. Workloads that need
FIPS should run on `debian-fips-node`.

As in the official Bun images, `node` is a symlink to Bun (Node.js compatibility mode), and the
distroless variant includes `/usr/bin/env`, so npm packages' `#!/usr/bin/env node` launchers
(`node_modules/.bin/prisma`, for example) run unchanged.

### backup

Published as `debian-fipsbase-backup` (tags `latest`, `<rclone version>`;
no `-dev` variant) for backup jobs: dump Postgres, encrypt with age, copy with rclone. It is
assembled from Debian packages onto the distroless base, runs as `nonroot` by default, and has
no package manager, but it **has a shell on purpose**, so it isn't in the distroless no-shell
check.

- `age` and the PostgreSQL client (`postgresql-client-<POSTGRES_MAJOR>`, 17 by default; match
  your server's major) come from Debian and update through apt. `pg_dump`, `pg_dumpall`,
  `pg_restore`, `psql` and `pg_isready` are linked into `/usr/local/bin`; Debian's Perl
  `pg_wrapper` isn't included.
- `rclone` is the upstream release binary, pinned by checksum (Debian's is years behind).
- **Not a FIPS runtime for age or rclone.** age uses X25519, ChaCha20-Poly1305 and scrypt, which
  aren't FIPS approved, and Go's `fips140=only` mode refuses age's X25519, so this image clears
  `GODEBUG`. rclone isn't built with `GOFIPS140`. libpq (TLS, SCRAM) still uses the base's
  OpenSSL FIPS provider.

## Building and testing

```sh
make build   # docker buildx bake --load: every published image plus the test images
make test    # every test suite against the distroless and dev variants of both providers
make lint    # hadolint, shellcheck, actionlint, markdownlint, gofmt/vet
```

Versions live in [docker-bake.hcl](docker-bake.hcl), and every download is pinned by checksum.
Distroless images have no shell to run tests in, so each has an unpublished `:test` variant: the
distroless image plus busybox and the `openssl` CLI.

## Updates and CI

- [build.yml](.github/workflows/build.yml) builds and tests every image on native amd64 and
  arm64 runners for each pull request and push to `main` that changes the images (docs-only
  changes skip the build), and weekly; every build reruns
  `apt-get upgrade`. Images are checked with Dockle (failing on distroless findings) and scanned
  with Grype (results in code scanning; report-only, with the [OpenVEX](vex/) statements
  applied). On `main`, images are published with SBOMs, provenance attestations and cosign
  signatures, a GitHub Release records the build with signed SBOMs, and the registry keeps the
  40 newest tagged images per package (at least the 10 most recent builds, matching the 10
  build releases). Each publish also pushes the [`fips-nginx-ingress`](docs/chart.md) Helm
  chart for that build's NGINX Ingress image, signed with cosign; every run lints it and renders
  it with production's values.
- [security-updates.yml](.github/workflows/security-updates.yml) checks daily (except Mondays,
  when the weekly build runs) whether Debian has published a security update for a package in
  the images, and if so rebuilds them with a fresh `apt-get upgrade`, so Debian security fixes
  land within a day.
- [update-pins.yml](.github/workflows/update-pins.yml) opens (or updates) one pull request weekly
  when a pinned upstream release has a newer version (Debian digest, Node.js, npm, Go, Bun, .NET,
  Bouncy Castle TLS, NGINX Ingress Controller with its NGINX version, rclone), and build.yml
  merges it once lint and both architecture builds pass, then publishes from main. A controller release
  whose template patch no longer applies fails the build and stays open. **The OpenSSL FIPS
  provider and `bc-fips` versions are never changed automatically**, since only certified
  versions belong there. Python and OpenJDK update through apt.
- Every build reruns `apt-get upgrade` when the published images have pending Debian security
  updates, and fails rather than publish images that still have them. Dependabot pull requests
  merge automatically once the required checks pass, and
  [alerts.yml](.github/workflows/alerts.yml) checks every three hours and opens an issue when
  an automated run on `main` fails or a pin update pull request fails its build or sits unmerged
  for two days (closed once that's fixed).
- [codeql.yml](.github/workflows/codeql.yml) and [scorecard.yml](.github/workflows/scorecard.yml)
  check the workflows and the repository's security practices; Dependabot keeps the pinned
  actions current.

See [SECURITY.md](SECURITY.md) to report a vulnerability, [CHANGELOG.md](CHANGELOG.md) for
changes, and [docs/compliance.md](docs/compliance.md) for the NIST and CJIS control mapping.

## License

The build configuration in this repository is licensed under the [Apache License 2.0](LICENSE).
The images contain third-party software under its own licenses: each Debian package's terms are
in `/usr/share/doc/<package>/copyright`, the OpenSSL FIPS provider's in
`/usr/share/doc/openssl-fips-provider/`, and Node.js, Bun, rclone, .NET and Bouncy Castle ship their
license files alongside their binaries.
