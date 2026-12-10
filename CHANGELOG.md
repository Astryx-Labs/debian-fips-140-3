# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses
[Semantic Versioning](https://semver.org/) for repository releases. Published images are also
rebuilt weekly, and within a day of a Debian security update for a package in them; those rebuilds
get `build-YYYYMMDDHHMM-<sha>` releases with signed SBOMs rather than changelog entries.

## [Unreleased]

### Added

- `fips-nginx-ingress` ([docs/chart.md](docs/chart.md)): a Helm chart wrapping F5's
  `nginx-ingress` chart 2.7.3 (vendored, pinned by SHA-256) with the FIPS image and production
  defaults, including a CiliumNetworkPolicy. Every publishing build pushes it to
  `oci://ghcr.io/astryx-labs/charts/fips-nginx-ingress` as `<F5 version>-fips.<YYYYMMDDHHMM>`,
  signed with cosign keyless; every run lints and renders it. A `chart_tag` dispatch publishes
  it for an existing build.
- `debian-fipsbase-backup` (`images/backup`): rclone (pinned release), age and the PostgreSQL
  17 client (Debian) with bash and coreutils on the FIPS base, for backup CronJobs. Tested in
  CI, scanned by the daily Trivy check, and bumped by update-pins (rclone).
- Fully automated updates: builds refresh apt whenever the published images have pending Debian
  security updates and refuse to publish stale packages; Dependabot pull requests merge
  automatically; the NGINX Ingress Controller and NGINX are bumped by update-pins; a failed
  automated run opens an issue.
- NIST hardening: distroless images are tested for setuid/setgid files, world-writable paths and
  `/etc/shadow`; Dockle (CIS Docker Benchmark) runs in CI and fails on distroless-image findings.
- cosign keyless signatures on every published image, and a Sigstore bundle for every SBOM in
  the build releases.
- A daily check that rebuilds the images when Debian publishes a security update for a package
  in them.
- OpenVEX statements for known findings ([vex/](vex/)), applied to the Grype scans. The first
  records the five published vulnerabilities in `bc-fips` 2.1.1, which the Java image keeps
  because the fixed releases aren't CMVP validated.
- [docs/compliance.md](docs/compliance.md): NIST and CJIS control mapping with evidence.
- `install-packages` in every `-dev` image, so apps can build their own distroless runtime with
  extra Debian packages (fonts, `libstdc++`, ...), keeping copyright files and SBOM records.
- `debian-fipsbase-bun`: `node` is a symlink to Bun (Node.js compatibility mode, as in the
  official Bun images), and the distroless variant includes `/usr/bin/env`, so npm launchers
  such as `node_modules/.bin/prisma` run unchanged.
- Distroless variants of every runtime image: no shell or package manager, running as `nonroot`
  (65532). The existing images become the `-dev` variants.
- `debian-fips-python`: Debian's Python 3.13, with `hashlib` and `hmac` restricted to OpenSSL's
  FIPS provider for security use.
- `debian-fips-dotnet`: the ASP.NET Core 10 runtime (distroless) and .NET 10 SDK (`-dev`).
- `debian-fips-java`: Debian's OpenJDK 21 with Bouncy Castle FIPS (BC-FJA 2.1.1, CMVP #4943)
  as the only cryptography provider.
- `debian-fips-nginx-ingress`: the F5 NGINX Ingress Controller 5.6.3 (NGINX OSS 1.31.6), with
  NGINX's TLS through the OpenSSL FIPS provider (hybrid ML-KEM key exchange), an AES-256-only TLS
  policy for client and backend connections, and the controller built with the Go FIPS module.
- Copyright and license files for every package and runtime in the distroless images, with a
  test that enforces it.
- GitHub Release per published build with SPDX SBOMs, an automated pin-bump workflow, OpenSSF
  Scorecard, `SECURITY.md` and an Apache-2.0 `LICENSE`.

### Changed

- The repository moved to the Astryx Labs organization. Images and the chart now publish to
  `ghcr.io/astryx-labs/`, and signatures and attestations name
  `github.com/Astryx-Labs/debian-fips-140-3`. `ghcr.io/worlddrknss/` is no longer updated.
- **`latest` now uses the OpenSSL 3.5.9 FIPS provider** (FIPS 140-3 validated, CMVP #5586),
  replacing 3.1.2 (#4985). It adds ML-KEM, ML-DSA, SLH-DSA and hybrid post-quantum TLS
  (`X25519MLKEM768` by default) to every image. The provider is installed with
  `fipsinstall -pedantic`, as its Security Policy requires, and tests check its Approved-mode
  settings, that TLS 1.2 requires Extended Master Secret and that X25519 is refused outside the
  hybrid group. The base Dockerfile accepts only provider versions with an active CMVP
  certificate and fails if `OPENSSL_FIPS_VERSION` and `OPENSSL_FIPS_CMVP` disagree, so an
  image's CMVP label can't misstate its provider.
- **The Bun image is now `debian-fipsbase-bun`**, since Bun's own crypto isn't FIPS validated.
  `debian-fips-bun` is no longer updated.
- `GODEBUG=fips140=only` is set in the base images, so Go binaries built with `GOFIPS140` reject
  non-approved algorithms on them by default.

### Removed

- **The `-pqc` and `-pqc-dev` tags.** Their post-quantum algorithms are now in the validated
  `latest` images; move to `latest` / `latest-dev`. The old `-pqc` tags are no longer rebuilt
  and will be removed by the registry cleanup.

### Fixed

- Automation alerts now cover the pin update pull request and dispatched builds. They check
  state every three hours instead of waiting for `workflow_run` events, which GitHub doesn't
  send for runs started by `GITHUB_TOKEN`, and also flag a pin update left unmerged for two days.

- Build tags include the time (`YYYYMMDDHHMM-<commit>`), so builds from the same day sort in
  order for tools that pick the newest tag.
- `debian-fips-nginx-ingress` runs from `/`, so the controller can read its templates as
  UID 101 (it inherited `/home/nonroot` as its working directory and crash-looped).
- `debian-fips-nginx-ingress` reloads NGINX without a shell. The controller ran `nginx -s reload`
  through `sh -c`, which the distroless image lacks, so no configuration was ever applied.
- Security rebuilds now rerun `apt-get upgrade`. They used to reuse the week's cached apt layer
  and publish the same packages, so the daily check fired again every day.
- Pin update pull requests merge again. Their checks never counted toward the required checks,
  so every update since October was left open; there is now one `update-pins/auto` pull request
  that is replaced by newer updates.
- The registry keeps 40 tagged images per package, so every build with a release (10) can still
  be pulled.

## [0.1.0] - 2026-09-25

### Added

- Initial FIPS 140-3 image family on Debian trixie-slim: base, Go, Node.js and Bun.
