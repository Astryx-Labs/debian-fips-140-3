# The fips-nginx-ingress Helm chart

`fips-nginx-ingress` deploys the [F5 NGINX Ingress Controller](https://github.com/nginx/kubernetes-ingress)
with this repository's FIPS image (`debian-fips-nginx-ingress`). It is an umbrella chart: F5's
official `nginx-ingress` chart, unmodified, as a dependency, plus our defaults and one template
of our own.

- **Source:** [`charts/fips-nginx-ingress/`](../charts/fips-nginx-ingress/).
- **Published:** `oci://ghcr.io/worlddrknss/charts/fips-nginx-ingress`, one version per image
  build, signed with cosign (keyless, from [build.yml](../.github/workflows/build.yml)).
- **Checks and packaging:** [`scripts/chart.sh`](../scripts/chart.sh) (`version`, `check`,
  `package`). CI and local runs use the same script.

## What's in it

| File | What it does |
| --- | --- |
| `Chart.yaml` | The chart, and its dependency on F5's `nginx-ingress` chart from `https://helm.nginx.com/stable`. The dependency isn't aliased, so its values key is `nginx-ingress` |
| `Chart.lock` | The locked dependency version |
| `charts/nginx-ingress-<version>.tgz` | F5's chart, vendored, so packaging needs no network and is checked against a pinned SHA-256 |
| `values.yaml` | The defaults that make it our NGINX: the FIPS image, the production controller settings (IngressClass `nginx`, custom resources on, snippets and F5 telemetry off, the NGINX config entries, an HTTP-only LoadBalancer Service, resources) and the CiliumNetworkPolicy. Comments say why each value is what it is |
| `values.schema.json` | Validates this chart's own keys; F5's schema validates everything under `nginx-ingress` |
| `templates/ciliumnetworkpolicy.yaml` | `ciliumNetworkPolicy`: admits connections to the controller pods only from the node (`host`) and the LAN CIDRs. `ciliumNetworkPolicy.enabled: false` leaves it out (clusters without Cilium) |

Some defaults are specific to the maintainer's cluster: the LoadBalancer address
(`lbipam.cilium.io/ips`), the trusted pod CIDR (`set-real-ip-from`) and the LAN CIDR. Override
them in values for any other cluster.

### Names and labels

Install it as release **`nginx-ingress`**. F5's chart then names its objects exactly as a plain
F5 install does (`nginx-ingress-controller`, ServiceAccount `nginx-ingress`, ...), and the
Deployment's selector and pod template labels are F5's two selector labels,
`app.kubernetes.io/name: nginx-ingress` and `app.kubernetes.io/instance: nginx-ingress`. A
subchart keeps its own `Chart.yaml`, so object labels also stay F5's
(`helm.sh/chart: nginx-ingress-2.7.3`, `app.kubernetes.io/version: 5.6.3`). Switching an
existing F5 release to this chart therefore changes nothing in the cluster (see
[Moving an F5 release to this chart](#moving-an-f5-release-to-this-chart)).

Selectors can't change on a running Deployment, so don't set `nameOverride`,
`controller.selectorLabels` or `controller.pod.extraLabels` on an existing release.
`scripts/chart.sh check` fails if the rendered Deployment selector isn't F5's two labels, which
also catches an F5 upgrade that changes them.

### The image tag

F5's chart falls back to its own `appVersion` (`5.6.3`) when `controller.image.tag` is empty,
which isn't one of our tags, and a subchart can't read its parent's `appVersion`. So `values.yaml`
leaves the tag empty in git, and `scripts/chart.sh package` writes the build's tag into the
packaged `values.yaml`: each published chart version deploys exactly the image it was published
with, without any values. Set `nginx-ingress.controller.image.tag` (or `digest`) to run another
build; production does, so Flux image automation can advance it. Since #38 there is one variant, with the validated OpenSSL 3.5.9 FIPS provider.

## Versioning

Image builds are tagged `YYYYMMDDHHMM-<commit>` (UTC) plus a variant suffix, which isn't
SemVer. The chart version is **F5's chart version with the build time as a numeric
prerelease**:

| Image build tag | Chart `version` | Chart `appVersion` (and default image tag) |
| --- | --- | --- |
| `202612041546-2d785da` | `2.7.3-fips.202612041546` | `202612041546-2d785da` |
| `202612110600-9f1c2ab` | `2.7.3-fips.202612110600` | `202612110600-9f1c2ab` |
| after an F5 upgrade to 2.8.0 | `2.8.0-fips.<build>` | `<build>` |

- **It says what it wraps:** the version before `-fips` is F5's chart version.
- **It only goes up:** SemVer compares numeric prerelease identifiers as numbers, so a later
  build always gets a higher version, and an F5 upgrade sorts above every build of the older F5
  chart. Publishing runs on `main` never overlap (build.yml's concurrency group) and each takes
  far longer than a minute, so no two builds share a timestamp.
- **No build metadata:** a `+` can't appear in an OCI tag (Helm rewrites it to `_`), and SemVer
  ordering, including Flux's semver ranges, ignores build metadata, so `2.7.3+…` versions
  couldn't be told apart.
- **Prerelease ranges:** being prereleases, these versions match a SemVer range only if the
  range itself has a prerelease, e.g. `>=2.7.3-0` in a Flux `OCIRepository`. Pinning
  `ref.tag` (as production does) needs no range.

In git, `Chart.yaml` stays at `version: 2.7.3-fips.0` and `appVersion: "0"`. Don't bump either
by hand: publishing sets both with `helm package --version <mapped> --app-version <tag>`.

```sh
scripts/chart.sh version 202612041546-2d785da          # 2.7.3-fips.202612041546
scripts/chart.sh check                                 # verify F5's archive, lint, render
scripts/chart.sh package 202612041546-2d785da /tmp/out # check, then the .tgz
```

Set `HELM=/path/to/helm` to choose the binary (CI pins Helm v4.3.2 by checksum,
[scripts/install-helm.sh](../scripts/install-helm.sh)).

## How it's published

[build.yml](../.github/workflows/build.yml):

- **Every run** (pull requests included) runs the `chart-check` job: `scripts/chart.sh check`
  verifies the vendored F5 archive's SHA-256, runs `helm lint --strict`, and renders the chart
  with production's values (the defaults plus an image tag).
- **A publishing build on `main`** (push, weekly, security rebuild or dispatch) runs the
  `chart` job once every image is pushed and signed:
  1. checks that `debian-fips-nginx-ingress:<build>` carries this workflow's cosign
     signature from `main`;
  2. packages the chart (`scripts/chart.sh package`);
  3. pushes it to `oci://ghcr.io/worlddrknss/charts/fips-nginx-ingress`, unless that version
     already exists; only a "not found" answer counts as unpublished, any other registry error
     fails the job;
  4. signs the pushed digest with cosign, keylessly, unless it's already signed. The identity is
     `https://github.com/worlddrknss/debian-fips-140-3/.github/workflows/build.yml@refs/heads/main`
     with issuer `https://token.actions.githubusercontent.com`, the same identity as the images.

Published versions are immutable: a version is never pushed twice. A change under `charts/`
counts as an image change, so merging it publishes a new build and with it a new chart
version.

Chart versions aren't pruned, but images are (the 40 newest tags per package, about 10
builds), so an old chart version's default image may no longer exist. Production sets the image
tag itself, so this only matters when installing an old chart version without values.

### First publish, or a chart for an existing build

Run **build** manually on `main` with `chart_tag` set to an existing build tag (the
`YYYYMMDDHHMM-<commit>` part). It builds no images: it checks that the image is
published and signed, then packages, pushes and signs the chart from `main`'s
`charts/fips-nginx-ingress`:

```sh
gh workflow run build.yml --ref main -f chart_tag=202612041546-2d785da
```

### Verifying a chart

```sh
cosign verify ghcr.io/worlddrknss/charts/fips-nginx-ingress:2.7.3-fips.202612041546 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity https://github.com/worlddrknss/debian-fips-140-3/.github/workflows/build.yml@refs/heads/main
helm show chart oci://ghcr.io/worlddrknss/charts/fips-nginx-ingress --version 2.7.3-fips.202612041546
```

Flux verifies the same signature with an `OCIRepository`'s `verify` (provider `cosign`,
`matchOIDCIdentity` with that issuer and subject).

## Upgrading F5's chart

The controller in the image (`NIC_VERSION` in [docker-bake.hcl](../docker-bake.hcl)) is bumped
by update-pins; F5's chart is bumped by hand, ideally to the chart release that ships the same
controller version (F5's chart `appVersion`), since its CRDs and RBAC are written for that
controller.

1. In `charts/fips-nginx-ingress/Chart.yaml`, set the dependency's `version` (and the comment's
   digest), and update the F5 `sources` link.
2. Re-vendor and relock, with network access to `helm.nginx.com`:

   ```sh
   cd charts/fips-nginx-ingress
   rm charts/nginx-ingress-*.tgz
   helm dependency update .
   ```

3. Check the archive against F5's index, and pin it in `scripts/chart.sh`
   (`NGINX_INGRESS_CHART_VERSION`, `NGINX_INGRESS_CHART_SHA256`):

   ```sh
   helm repo add nginx-stable https://helm.nginx.com/stable
   yq '.entries."nginx-ingress"[] | select(.version == "<version>") | .digest' \
     "$(helm env HELM_REPOSITORY_CACHE)/nginx-stable-index.yaml"
   sha256sum charts/nginx-ingress-<version>.tgz
   ```

4. Read F5's release notes for values renamed or removed, and changed CRDs. `helm template`
   the old and new chart with production's values and compare: anything that disappears from the
   render is deleted on upgrade, and a change to the Deployment's selector or pod template labels
   recreates or rolls the pods (`scripts/chart.sh check` fails on a selector change).
5. Open a pull request. The chart's version moves to `<new F5 version>-fips.<build>` on the next
   publish.

Helm never upgrades CRDs from a chart's `crds/` directory on its own; Flux does when the
HelmRelease sets `install.crds`/`upgrade.crds: CreateReplace` (production does).

## Moving an F5 release to this chart

An existing release of F5's `nginx-ingress` chart (release name `nginx-ingress`) moves to this
chart as an ordinary `helm upgrade` of the same release: point the release at this chart and
move its values under the `nginx-ingress:` key (anything equal to this chart's defaults can be
dropped). Rendered with the same values, this chart produces the same objects as F5's chart plus
the CiliumNetworkPolicy, with the same names, labels, selectors and pod templates, so the
upgrade changes no Deployment and restarts no pod. If the CiliumNetworkPolicy already exists
outside Helm, give it Helm's ownership metadata first (or let the upgrade take ownership), and
make sure whatever applied it before doesn't delete it once it's removed there.
