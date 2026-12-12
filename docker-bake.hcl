# Builds the FIPS image family.
#
# Every image uses the OpenSSL FIPS provider 3.5.9 (FIPS 140-3 validated,
# CMVP #5586, with ML-KEM, ML-DSA and SLH-DSA). Every image except Go and
# backup is built in two variants:
#
#   ""      distroless runtime (no shell or package manager)
#   "-dev"  Debian slim with a shell and apt
#
# Targets are named <image><variant> (base, base-dev, ...) and tagged
# latest<variant> and <version><variant>. Language images take the base through
# named contexts, so one bake invocation builds everything without pushing
# the base to a registry first.
#
#   docker buildx bake --load              # all published images
#   docker buildx bake --load test         # the test images (never published)
#   docker buildx bake --load node node-dev

# Registry prefix including the trailing slash, e.g. "ghcr.io/owner/".
variable "REGISTRY" {
  default = ""
}

# Extra per-build tag, e.g. "20260924-abc1234". CI sets it so every build
# stays addressable after latest moves on.
variable "BUILD_TAG" {
  default = ""
}

# CI pushes each architecture untagged, by digest, and a later job joins the
# digests into multi-arch tags. See .github/workflows/build.yml.
variable "PUSH_BY_DIGEST" {
  default = false
}

# GitHub Actions cache scope suffix, e.g. "amd64". When set, every target
# reads and writes its own gha cache scope. Empty locally.
variable "CACHE_ARCH" {
  default = ""
}

variable "DEBIAN_IMAGE" {
  default = "debian:trixie-slim@sha256:8aa5a7bf5a1955bddbe7d74fcdd0b91ab30e74362a8b73af672b0481b35b44a0"
}

# Any new value reruns the base image's apt layer. CI sets the ISO week.
variable "APT_REFRESH" {
  default = ""
}

# The validated provider. Changing it is a compliance decision, never an
# automated bump: only versions with an active CMVP certificate belong here.
variable "OPENSSL_FIPS_VERSION" {
  default = "3.5.9"
}

variable "GO_VERSION" {
  default = "1.27.5"
}

variable "NODE_VERSION" {
  default = "24.24.0"
}

variable "NPM_VERSION" {
  default = "11.21.3"
}

variable "BUN_VERSION" {
  default = "1.4.5"
}

# .NET runtime (ASP.NET Core, distroless) and SDK (dev).
variable "DOTNET_VERSION" {
  default = "10.0.16"
}

variable "DOTNET_SDK_VERSION" {
  default = "10.0.405"
}

# Java comes from Debian (openjdk-<major>-jre/jdk-headless). BC-FJA 2.1.1 is
# certified for Java 8, 11, 17 and 21, so this stays 21 until a BC FIPS
# certificate covers a newer major.
variable "JAVA_VERSION" {
  default = "21"
}

# F5 NGINX Ingress Controller source release and the NGINX OSS version its
# Debian image uses (nginx.org mainline packages).
variable "NIC_VERSION" {
  default = "5.8.2"
}

variable "NGINX_VERSION" {
  default = "1.31.11"
}

# Python comes from Debian (security updates arrive through apt), so this is
# only the version tag. It must match trixie's python3; the build fails
# otherwise.
variable "PYTHON_VERSION" {
  default = "3.13"
}

# rclone release binary for the backup image (update-pins bumps it), and the
# PostgreSQL client major from Debian, which must match the servers it dumps.
variable "RCLONE_VERSION" {
  default = "1.76.1"
}

variable "POSTGRES_MAJOR" {
  default = "17"
}

variable "VARIANTS" {
  default = ["", "-dev"]
}

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

# CMVP certificate for each supported OpenSSL FIPS provider version.
function "openssl_cmvp" {
  params = [version]
  result = version == "3.5.9" ? "5586" : "in-process"
}

# Dockerfile stage for a variant.
function "stage" {
  params = [variant]
  result = variant == "-dev" ? "dev" : "runtime"
}

function "tags" {
  params = [name, version, suffix]
  result = PUSH_BY_DIGEST ? [] : concat(
    ["${REGISTRY}${name}:latest${suffix}", "${REGISTRY}${name}:${version}${suffix}"],
    BUILD_TAG != "" ? ["${REGISTRY}${name}:${BUILD_TAG}${suffix}"] : [],
  )
}

# SBOM and max-mode provenance attestations are stored with pushed images.
# The docker exporter used by --load can't carry them.
function "attest" {
  params = []
  result = PUSH_BY_DIGEST ? ["type=sbom", "type=provenance,mode=max"] : []
}

function "cache_from" {
  params = [name]
  result = CACHE_ARCH != "" ? ["type=gha,scope=${name}-${CACHE_ARCH}"] : []
}

function "cache_to" {
  params = [name]
  result = CACHE_ARCH != "" && !PUSH_BY_DIGEST ? ["type=gha,scope=${name}-${CACHE_ARCH},mode=max"] : []
}

function "output" {
  params = [name]
  result = PUSH_BY_DIGEST ? [
    "type=image,name=${REGISTRY}${name},push-by-digest=true,name-canonical=true,push=true",
  ] : []
}

# Named contexts for a language image: the base, as both variants. Test
# targets additionally get the base test image.
function "base_contexts" {
  params = []
  result = {
    fips-base     = "target:base"
    fips-base-dev = "target:base-dev"
  }
}

function "base_args" {
  params = []
  result = {
    BASE_IMAGE      = "fips-base"
    BASE_DEV_IMAGE  = "fips-base-dev"
    BASE_TEST_IMAGE = "fips-base-test"
    DEBIAN_IMAGE    = DEBIAN_IMAGE
  }
}

# ---------------------------------------------------------------------------
# Groups
# ---------------------------------------------------------------------------

# Published images.
group "default" {
  targets = ["base", "go", "node", "bun", "python", "dotnet", "java", "nginx-ingress", "backup"]
}

# Distroless variants plus busybox and the openssl CLI, for running tests/.
# Built and loaded in CI, never pushed.
group "test" {
  targets = ["base-test", "node-test", "bun-test", "python-test", "dotnet-test", "java-test", "nginx-ingress-test", "backup-test"]
}

# ---------------------------------------------------------------------------
# base
# ---------------------------------------------------------------------------

target "base" {
  name = "base${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/base/Dockerfile"
  target     = stage(variant)
  args = {
    DEBIAN_IMAGE         = DEBIAN_IMAGE
    APT_REFRESH          = APT_REFRESH
    OPENSSL_FIPS_VERSION = OPENSSL_FIPS_VERSION
    OPENSSL_FIPS_CMVP    = openssl_cmvp(OPENSSL_FIPS_VERSION)
  }
  tags       = tags("debian-fips-base", OPENSSL_FIPS_VERSION, variant)
  output     = output("debian-fips-base")
  attest     = attest()
  cache-from = cache_from("base${variant}")
  cache-to   = cache_to("base${variant}")
}

target "base-test" {
  context    = "."
  dockerfile = "images/base/Dockerfile"
  target     = "test"
  args = {
    DEBIAN_IMAGE         = DEBIAN_IMAGE
    APT_REFRESH          = APT_REFRESH
    OPENSSL_FIPS_VERSION = OPENSSL_FIPS_VERSION
    OPENSSL_FIPS_CMVP    = openssl_cmvp(OPENSSL_FIPS_VERSION)
  }
  tags       = ["debian-fips-base:test"]
  cache-from = cache_from("base-test")
  cache-to   = cache_to("base-test")
}

# ---------------------------------------------------------------------------
# go: a toolchain image, so it has one variant, built on the validated dev
# base. The static binaries it builds run on the distroless base.
# ---------------------------------------------------------------------------

target "go" {
  context    = "."
  dockerfile = "images/go/Dockerfile"
  contexts = {
    fips-base-dev = "target:base-dev"
  }
  args = {
    BASE_IMAGE   = "fips-base-dev"
    DEBIAN_IMAGE = DEBIAN_IMAGE
    GO_VERSION   = GO_VERSION
  }
  tags       = tags("debian-fips-go", GO_VERSION, "")
  output     = output("debian-fips-go")
  attest     = attest()
  cache-from = cache_from("go")
  cache-to   = cache_to("go")
}

# ---------------------------------------------------------------------------
# node
# ---------------------------------------------------------------------------

target "node" {
  name = "node${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/node/Dockerfile"
  target     = stage(variant)
  contexts   = base_contexts()
  args = merge(base_args(), {
    NODE_VERSION = NODE_VERSION
    NPM_VERSION  = NPM_VERSION
  })
  tags       = tags("debian-fips-node", NODE_VERSION, variant)
  output     = output("debian-fips-node")
  attest     = attest()
  cache-from = cache_from("node${variant}")
  cache-to   = cache_to("node${variant}")
}

target "node-test" {
  context    = "."
  dockerfile = "images/node/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args = merge(base_args(), {
    NODE_VERSION = NODE_VERSION
    NPM_VERSION  = NPM_VERSION
  })
  tags       = ["debian-fips-node:test"]
  cache-from = cache_from("node-test")
  cache-to   = cache_to("node-test")
}

# ---------------------------------------------------------------------------
# bun. Published as debian-fipsbase-bun: the base is FIPS-configured, Bun's
# own crypto is not. See images/bun/Dockerfile.
# ---------------------------------------------------------------------------

target "bun" {
  name = "bun${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/bun/Dockerfile"
  target     = stage(variant)
  contexts   = base_contexts()
  args = merge(base_args(), {
    BUN_VERSION = BUN_VERSION
  })
  tags       = tags("debian-fipsbase-bun", BUN_VERSION, variant)
  output     = output("debian-fipsbase-bun")
  attest     = attest()
  cache-from = cache_from("bun${variant}")
  cache-to   = cache_to("bun${variant}")
}

target "bun-test" {
  context    = "."
  dockerfile = "images/bun/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args = merge(base_args(), {
    BUN_VERSION = BUN_VERSION
  })
  tags       = ["debian-fipsbase-bun:test"]
  cache-from = cache_from("bun-test")
  cache-to   = cache_to("bun-test")
}

# ---------------------------------------------------------------------------
# python: Debian's python3, with hashlib enforced by sitecustomize.py.
# ---------------------------------------------------------------------------

target "python" {
  name = "python${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/python/Dockerfile"
  target     = stage(variant)
  contexts   = base_contexts()
  args       = merge(base_args(), { PYTHON_VERSION = PYTHON_VERSION })
  tags       = tags("debian-fips-python", PYTHON_VERSION, variant)
  output     = output("debian-fips-python")
  attest     = attest()
  cache-from = cache_from("python${variant}")
  cache-to   = cache_to("python${variant}")
}

target "python-test" {
  context    = "."
  dockerfile = "images/python/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args       = merge(base_args(), { PYTHON_VERSION = PYTHON_VERSION })
  tags       = ["debian-fips-python:test"]
  cache-from = cache_from("python-test")
  cache-to   = cache_to("python-test")
}

# ---------------------------------------------------------------------------
# dotnet: ASP.NET Core runtime (distroless) and SDK (dev).
# ---------------------------------------------------------------------------

target "dotnet" {
  name = "dotnet${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/dotnet/Dockerfile"
  target     = stage(variant)
  contexts   = base_contexts()
  args = merge(base_args(), {
    DOTNET_VERSION     = DOTNET_VERSION
    DOTNET_SDK_VERSION = DOTNET_SDK_VERSION
  })
  tags       = tags("debian-fips-dotnet", DOTNET_VERSION, variant)
  output     = output("debian-fips-dotnet")
  attest     = attest()
  cache-from = cache_from("dotnet${variant}")
  cache-to   = cache_to("dotnet${variant}")
}

target "dotnet-test" {
  context    = "."
  dockerfile = "images/dotnet/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args = merge(base_args(), {
    DOTNET_VERSION     = DOTNET_VERSION
    DOTNET_SDK_VERSION = DOTNET_SDK_VERSION
  })
  tags       = ["debian-fips-dotnet:test"]
  cache-from = cache_from("dotnet-test")
  cache-to   = cache_to("dotnet-test")
}

# ---------------------------------------------------------------------------
# java: Debian's OpenJDK with Bouncy Castle FIPS as the only crypto provider.
# ---------------------------------------------------------------------------

target "java" {
  name = "java${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/java/Dockerfile"
  target     = stage(variant)
  contexts   = base_contexts()
  args       = merge(base_args(), { JAVA_VERSION = JAVA_VERSION })
  tags       = tags("debian-fips-java", JAVA_VERSION, variant)
  output     = output("debian-fips-java")
  attest     = attest()
  cache-from = cache_from("java${variant}")
  cache-to   = cache_to("java${variant}")
}

target "java-test" {
  context    = "."
  dockerfile = "images/java/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args       = merge(base_args(), { JAVA_VERSION = JAVA_VERSION })
  tags       = ["debian-fips-java:test"]
  cache-from = cache_from("java-test")
  cache-to   = cache_to("java-test")
}

# ---------------------------------------------------------------------------
# nginx-ingress: F5 NGINX Ingress Controller (NGINX OSS). The controller is
# compiled by the go target; NGINX runs on the base.
# ---------------------------------------------------------------------------

target "nginx-ingress" {
  name = "nginx-ingress${variant}"
  matrix = {
    variant = VARIANTS
  }
  context    = "."
  dockerfile = "images/nginx-ingress/Dockerfile"
  target     = stage(variant)
  contexts   = merge(base_contexts(), { fips-go = "target:go" })
  args = merge(base_args(), {
    GO_IMAGE      = "fips-go"
    NIC_VERSION   = NIC_VERSION
    NGINX_VERSION = NGINX_VERSION
  })
  tags       = tags("debian-fips-nginx-ingress", NIC_VERSION, variant)
  output     = output("debian-fips-nginx-ingress")
  attest     = attest()
  cache-from = cache_from("nginx-ingress${variant}")
  cache-to   = cache_to("nginx-ingress${variant}")
}

target "nginx-ingress-test" {
  context    = "."
  dockerfile = "images/nginx-ingress/Dockerfile"
  target     = "test"
  contexts = merge(base_contexts(), {
    fips-base-test = "target:base-test"
    fips-go        = "target:go"
  })
  args = merge(base_args(), {
    GO_IMAGE      = "fips-go"
    NIC_VERSION   = NIC_VERSION
    NGINX_VERSION = NGINX_VERSION
  })
  tags       = ["debian-fips-nginx-ingress:test"]
  cache-from = cache_from("nginx-ingress-test")
  cache-to   = cache_to("nginx-ingress-test")
}

# ---------------------------------------------------------------------------
# backup: rclone, age and the PostgreSQL client with a shell, for backup
# CronJobs. Published as debian-fipsbase-backup: age and rclone use their own
# non-validated crypto. One variant (it has a shell already).
# See images/backup/Dockerfile.
# ---------------------------------------------------------------------------

target "backup" {
  context    = "."
  dockerfile = "images/backup/Dockerfile"
  target     = "runtime"
  contexts   = base_contexts()
  args = merge(base_args(), {
    RCLONE_RELEASE = RCLONE_VERSION
    POSTGRES_MAJOR = POSTGRES_MAJOR
  })
  tags       = tags("debian-fipsbase-backup", RCLONE_VERSION, "")
  output     = output("debian-fipsbase-backup")
  attest     = attest()
  cache-from = cache_from("backup")
  cache-to   = cache_to("backup")
}

target "backup-test" {
  context    = "."
  dockerfile = "images/backup/Dockerfile"
  target     = "test"
  contexts   = merge(base_contexts(), { fips-base-test = "target:base-test" })
  args = merge(base_args(), {
    RCLONE_RELEASE = RCLONE_VERSION
    POSTGRES_MAJOR = POSTGRES_MAJOR
  })
  tags       = ["debian-fipsbase-backup:test"]
  cache-from = cache_from("backup-test")
  cache-to   = cache_to("backup-test")
}
