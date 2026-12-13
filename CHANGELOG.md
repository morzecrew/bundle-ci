# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.17.0] - 2026-12-13

### Added

- **Bundles can carry an ML-DSA-65 signature beside minisign's.** Pass `release-mldsa-pubkey` or `dev-mldsa-pubkey` and the `mldsa-key` secret from `morzer release key generate`: the build signs and verifies both, and `smoke-install` trusts both. Pull requests sign with a throwaway ML-DSA key too.

## [0.16.1] - 2026-12-11

### Added

- On a Mac, a failed smoke install runs the product's own `diagnose` from its smoke hooks' directory, after `morzer status` and `morzer logs`, to show what its hooks started beside the installation.

### Fixed

- On a Mac, an install that waits out its health checks now fails within 20 minutes, so the diagnosis runs. It ran past the job's 30 minutes, which cancelled the job before any diagnosis.

## [0.16.0] - 2026-12-11

### Added

- `smoke-platform: linux darwin` smoke-tests a bundle in the Linux rigs and on a Mac both, for a release that runs Compose on Linux and launchd on a Mac. The Mac runs the hooks in the new `smoke-hooks-darwin` when it is set.

## [0.15.0] - 2026-12-10

### Added

- **A bundle made for a Mac alone can be smoke-tested and published.** `bundle.yml` takes `smoke-platform: darwin`, which installs the archive on a GitHub-hosted Apple-silicon Mac, then runs `morzer doctor` and the smoke hooks there, in place of the Linux rigs. It runs no `smoke-update`.

## [0.14.1] - 2026-12-07

### Fixed

- Bundles build again: the tools install Ubuntu's security update of zstd, `1.5.5+dfsg2-2ubuntu0.1`. It replaced the pinned `1.5.5+dfsg2-2build1.1`, which then left the archive's index, so `apt-get install` refused the pin and every build failed before packing.

## [0.14.0] - 2026-12-06

### Added

- **Smoke hooks run in waves, side by side.** Each `wave-*/` directory in `smoke-hooks` becomes a `smoke-install` job of its own, named `smoke-install (wave-…)`, with a rig of its own. It runs the top-level hooks, then the wave's. A run takes as long as its longest wave, not the sum of every hook. A product with no `wave-*/` runs as before. `rehearse.sh` runs the waves one after another.

## [0.13.0] - 2026-11-26

### Added

- **The release key can be kept to release tags.** `bundle.yml` and `retention.yml` take `environment`, the GitHub environment the job that reads the secret runs in, none unless set. A key held only in an environment limited to `v*` tags then signs nothing a branch builds; the caller still passes it by name.

## [0.12.2] - 2026-11-24

### Fixed

- The rigs install zstd with its library upgraded beside it. The Docker image carries zstd-libs 1.5.7, and with zstd 1.6.0 in Alpine's repository `apk add zstd` left the old library in place, so the new zstd failed to load ("symbol not found") and no rig could unpack morzer.

## [0.12.1] - 2026-11-14

### Fixed

- **Two jobs on one runner no longer fail each other's image-cache prune.** Both walked the shared cache, and the second failed on entries the first had just removed (`find: … No such file or directory`), failing its smoke test. A prune now passes over what disappears mid-walk.

## [0.12.0] - 2026-11-14

### Added

- **One run can build several bundles.** `bundle.yml`, `publish.yml` and `github-release.yml` take `artifact`, the name the archive travels under, `bundle` unless set. Two bundles built in one run overwrote each other's archive, so the second smoke test installed the first bundle, or found none.

- **A private repository on GitHub Free or Team can publish.** `publish.yml`'s new `attest` input, `true` unless set, turns off the provenance attestation, which those plans don't offer for private repositories: the step failed every publish after the bundle was pushed.

## [0.11.0] - 2026-11-11

### Added

- **`smoke-update` can be skipped.** `bundle.yml`'s new `smoke-update` input, `true` unless set, turns the job off for a release that can't be updated to in place and is installed again instead. Since a publish waits for the bundle job, such a release could not be published at all.

## [0.10.1] - 2026-11-11

### Fixed

- **Job containers resolve names again.** Each gets public DNS resolvers through the new `container-options` input (`--dns 1.1.1.1 --dns 8.8.8.8` unless set): on GitHub-hosted runners the runner's own failed in them, and builds died at `apt-get`. Empty keeps the runner's.

## [0.10.0] - 2026-11-09

### Added

- **`ship-pubkey` ships the signing key in the bundle.** With it on, `bundle.yml` writes the public half of the key the build signs with as the bundle's `minisign.pub` before the build, so the signature covers it and `morzer init` (0.15.0 or later) given no key can trust a release on first use. Off by default.

## [0.9.2] - 2026-11-08

### Changed

- A smoke install leaves out each `--set` in `init-args` that the release it installs does not declare, and names it. A bundle that drops a parameter with no default can keep it in `init-args` for the published release `smoke-update` installs first, which `morzer init` otherwise refuses either way.

## [0.9.1] - 2026-11-08

### Fixed

- Tools download from GitHub releases with the job's token, and retry. Anonymous release downloads failed for hours with HTTP 504 while authenticated ones went through, which stopped every job at installing its tools. `rehearse.sh` uses a `GITHUB_TOKEN` you set for that download alone.

## [0.9.0] - 2026-11-08

### Added

- `publish.yml` attests the published bundle's build provenance, signed for the workflow run that built it. Check it with `gh attestation verify oci://ghcr.io/<owner>/<package>:<version> --owner <owner>`.

- `smoke-update` first checks that `morzer update` refuses two altered copies of the new bundle, one byte changed under the signed SHA256SUMS and SHA256SUMS rewritten to match, and that the installed release stays. `smoke.sh tamper` runs the check.

### Changed

- **Breaking:** the job calling `publish.yml` must also grant `id-token: write` and `attestations: write`, for the provenance; without them the workflow does not start. The README's callers show the permissions.

## [0.8.0] - 2026-11-07

### Added

- `github-release.yml`: a product's release workflow calls it after `publish.yml` to create the tag's GitHub release, with the version's CHANGELOG section as its notes and the signed bundle archive attached. Two bundles released from one tag share the release, each attaching its archive; `changelog` names another file for a second bundle released on its own.

## [0.7.0] - 2026-11-07

### Added

- `morzer-version` (`REHEARSE_MORZER_VERSION` for `rehearse.sh`, `MORZER_VERSION` for `tools.sh`): the morzer release the build and the rigs install, 0.13.0 or later, checked by its release signature as the pinned one is. Empty takes the pin, so a product can move to a new morzer without a bundle-ci release.

### Changed

- The rig and the build install morzer 0.13.0, up from 0.12.0, so a bundle that declares `compatibility.database: none`, which needs 0.13.0, can be built and smoke-tested. Under 0.13.0, `update` refuses a release older than the one installed, and `doctor` exits 3 when a running service is unhealthy or a release health check fails.

### Fixed

- `smoke.sh update` passes `--allow-older`, so the smoke update of a pull request's build, versioned `0.0.0-pr.N`, and `rehearse.sh`'s update run under morzer 0.13.0, which refuses an update to a version that sorts below the installed one.

## [0.6.0] - 2026-11-07

### Added

- A second bundle in one repository. `bundle.yml` takes `bundle-dir` (default `bundle`), `package` (default the repository's name) and `tag-prefix` (default `v`); `publish.yml` takes `package` and `guard.yml` takes `tag-prefix`, as `retention.yml` already took `package`. `rehearse.sh` reads `REHEARSE_BUNDLE_DIR`, and `pin.sh` reads `PIN_BUNDLE_DIR`.
- `version.sh` reads `VERSION_TAG_PREFIX`: only tags `<prefix>X.Y.Z` are described, and any other tag is passed over.

### Changed

- `bundle.yml` passes `tag-prefix` to `version.sh`, so a dev version counts from the nearest `vX.Y.Z` tag and passes over any other tag. A nearer tag that is not `vX.Y.Z`, such as a bare `X.Y.Z` or another bundle's, no longer refuses the build.

### Fixed

- `rehearse.sh` skips the HTTP probe when `REHEARSE_PROBE_PATHS` is empty, as `bundle.yml` does for an empty `probe-paths`. It probed the default paths instead, so a product with no health port, such as dotdash, failed the rehearsal at the first probe.

## [0.5.0] - 2026-11-07

### Added

- Pre-apply smoke hooks: `.github/smoke.d/pre-apply/*.sh` run inside `smoke.sh install`, after `morzer init` and the operator secrets and before the first `apply`, in `smoke-install`, in `smoke-update`'s install of the published bundle, and in `rehearse.sh`. A bundle that needs a domain, a parameter with no default, or a service it reaches before it can apply can now be smoke-tested. `smoke-update` checks out the product for them.
- `init-args` (`REHEARSE_INIT_ARGS` for `rehearse.sh`): what each smoke install adds to `morzer init`, such as `--domain` and a `--set` for each parameter with no default, which `init` refuses without.

### Changed

- The rig and the build install morzer 0.12.0, up from 0.9.0, so a bundle whose `min_manager_version` is above 0.9.0 can be built and smoke-tested.

## [0.4.1] - 2026-10-30

### Fixed

- `component-image.yml` tells the bundle repository again on a runner behind a proxy. `actions/create-github-app-token` v3 refused to run when `HTTPS_PROXY` was set ("Node.js native proxy support is not enabled"), so the bundle repository waited for its schedule. The token step now sets `NODE_USE_ENV_PROXY=1`.

## [0.4.0] - 2026-10-30

### Added

- `component-image.yml` catches up a lost build on a schedule: a scheduled run on `main` rebuilds only the images whose `main` lags, as a push does, instead of every image. A build that hung or was cancelled no longer waits for the next push. The README's component example runs hourly.

### Changed

- Every job has a `timeout-minutes`: 60 for an image build, 45 per smoke job, 30 for a bundle build, 10 to 20 otherwise. A job on a hung self-hosted runner now fails then, instead of holding the caller's concurrency group for GitHub's 360 minutes.

## [0.3.1] - 2026-10-30

### Fixed

- `component-image.yml` no longer leaves a change unbuilt when a push's build fails or is cancelled. A push to `main` rebuilt the images whose paths changed since the push's previous commit, so a migration whose own build was lost stayed out of `main` while the next push rebuilt only the backend, and the bundle paired them. It now rebuilds each image whose paths changed since the commit its `main` was built from, as the image's `org.opencontainers.image.revision` label names it.

## [0.3.0] - 2026-10-30

### Added

- A product whose code shares one repository with its bundle builds both without committing pins back to it. `bundle.yml`'s `version-paths` names the code's paths beside `bundle`, so a commit to the code is a new dev version, and `pin: dev` with no `version` now works: the version is named before the pin edits the manifest. `pin: promote` releases the digests of the dev bundle the tagged commit was published as, and refuses a commit whose dev bundle retention pruned. The README's "A product in one repository" shows the callers.

## [0.2.1] - 2026-10-30

### Fixed

- An empty `probe-paths` no longer falls back to the default paths: a bundle that serves no HTTP passes it, and the smoke jobs skip the HTTP probe, leaving the health checks morzer runs at every apply.

## [0.2.0] - 2026-10-30

### Added

- `component-image.yml`, for a repository whose images a bundle pins. It builds the images whose paths changed (an `images` JSON input of name, package, context, Dockerfile, target, build-arg prefix and paths), pushes `main` and `sha-<commit>` from `main` and `X.Y.Z` from a release tag, labels each with the schema its migrations produce, tells the bundle repository through a GitHub App token limited to Contents write, and creates a release tag's GitHub release from the CHANGELOG and the image list.
- `component-retention.yml`, which keeps a component's last commit builds and newest untagged version, and never a version a release or `main` also tags.
- On a self-hosted runner, the smoke jobs keep every image a bundle pins in a cache on the runner's disk (`scripts/image-cache.sh`, OCI layouts under `~/.cache/bundle-ci/oci`, a multi-platform index with only `linux/amd64`'s layers) and load them into each rig, so the registry is asked only for images the runner has not seen. Images load into the rig in parallel. A copy that fails 4 times, or a load that fails twice, falls back to the rig's own pull; jobs sharing a runner copy an image once; entries unused for 14 days are pruned. `image-cache: false` turns it off.

## [0.1.2] - 2026-10-29

### Fixed

- A registry that drops one connection no longer fails a smoke job. `smoke.sh install` and `update` pull every image the archive pins by digest first, each tried up to 4 times with a growing pause, and morzer finds them present; a pull that fails 4 times stops the job and names the image.

## [0.1.1] - 2026-10-29

### Fixed

- A caller pinned to a release runs that release's scripts. v0.1.0's workflows checked bundle-ci out at `main` unless the caller passed `bundle-ci-ref`; their defaults now name the release.

## [0.1.0] - 2026-10-29

### Added

- Reusable workflows for a morzer bundle repository: `pin.yml` (the dev channel's pin and commit), `guard.yml` (a release tag's check), `bundle.yml` (build, sign, and smoke-test a fresh install and an update in a Docker-in-Docker rig), `publish.yml` (push a version, move its channel, and tag a release's component images `bundle-<version>`) and `retention.yml`.
- `scripts/rehearse.sh` runs the smoke jobs' install, hooks, update and rollback on a workstation, from a product's root.
- A product names its component keys, schema label, operator secrets and probe paths as inputs, and adds its own smoke checks as hooks in `.github/smoke.d`.

[Unreleased]: https://github.com/morzecrew/bundle-ci/compare/v0.17.0...HEAD
[0.17.0]: https://github.com/morzecrew/bundle-ci/compare/v0.16.1...v0.17.0
[0.16.1]: https://github.com/morzecrew/bundle-ci/compare/v0.16.0...v0.16.1
[0.16.0]: https://github.com/morzecrew/bundle-ci/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/morzecrew/bundle-ci/compare/v0.14.1...v0.15.0
[0.14.1]: https://github.com/morzecrew/bundle-ci/compare/v0.14.0...v0.14.1
[0.14.0]: https://github.com/morzecrew/bundle-ci/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/morzecrew/bundle-ci/compare/v0.12.2...v0.13.0
[0.12.2]: https://github.com/morzecrew/bundle-ci/compare/v0.12.1...v0.12.2
[0.12.1]: https://github.com/morzecrew/bundle-ci/compare/v0.12.0...v0.12.1
[0.12.0]: https://github.com/morzecrew/bundle-ci/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/morzecrew/bundle-ci/compare/v0.10.1...v0.11.0
[0.10.1]: https://github.com/morzecrew/bundle-ci/compare/v0.10.0...v0.10.1
[0.10.0]: https://github.com/morzecrew/bundle-ci/compare/v0.9.2...v0.10.0
[0.9.2]: https://github.com/morzecrew/bundle-ci/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/morzecrew/bundle-ci/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/morzecrew/bundle-ci/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/morzecrew/bundle-ci/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/morzecrew/bundle-ci/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/morzecrew/bundle-ci/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/morzecrew/bundle-ci/compare/v0.4.1...v0.5.0
[0.4.1]: https://github.com/morzecrew/bundle-ci/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/morzecrew/bundle-ci/compare/v0.3.1...v0.4.0
[0.3.1]: https://github.com/morzecrew/bundle-ci/compare/v0.3.0...v0.3.1
[0.3.0]: https://github.com/morzecrew/bundle-ci/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/morzecrew/bundle-ci/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/morzecrew/bundle-ci/compare/v0.1.2...v0.2.0
[0.1.2]: https://github.com/morzecrew/bundle-ci/compare/v0.1.1...v0.1.2
[0.1.1]: https://github.com/morzecrew/bundle-ci/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/morzecrew/bundle-ci/releases/tag/v0.1.0
