# bundle-ci

The CI pipeline of a [morzer](https://github.com/morzecrew/morzer) bundle
repository, as reusable workflows: pin the component images, build, sign and
smoke-test the bundle in a Docker-in-Docker rig, and publish it to ghcr behind
a `:main` dev channel and a `:stable` release channel. The component
repositories behind a bundle build and keep their images with it too
([below](#a-component-repository)).

A product repository keeps its bundle, a few thin workflows that call these,
and whatever only it checks. Everything else lives here, once.

## What a product repository holds

| Path | What it is |
|---|---|
| `bundle/` | the morzer bundle: `manifest.yaml`, Compose, secrets schema, hooks |
| `components.yaml` | `rollback_safe` of each component, which a release declares together |
| `.github/smoke.d/*.sh` | the product's own smoke checks, run in the rig after the install |
| `.github/smoke.d/pre-apply/*.sh` | what the rig needs before the first `apply` and `init` does not take: a service the product reaches, a value only the rig knows |
| `.github/workflows/{main,release,pr,retention}.yml` | the callers below |

The bundle is published to `ghcr.io/<owner>/<repository>`. Its component images
are pinned in `bundle/manifest.yaml` as `repo:tag@sha256:...`; the keys named
by `components` (default `backend migrations frontend`) are the ones this
pipeline moves.

A dev version counts from the nearest `vX.Y.Z` tag, so the first push to `main`
fails until one is reachable. Tag the repository's initial commit `v0.0.0`; a
commit without the callers runs no workflow when tagged.

## The workflows

| Workflow | Job | Needs |
|---|---|---|
| `pin.yml` | resolve each component's `main` to a digest, commit a changed pin to the product's main; outputs `sha` | `contents: write`, `packages: read` |
| `guard.yml` | refuse a release tag that is not `vX.Y.Z` on main; outputs `version` | `contents: read` |
| `bundle.yml` | build, sign, `smoke-install` and `smoke-update` (which first checks that `morzer update` refuses a tampered copy), or, for a bundle made for a Mac alone, `smoke-install-darwin` ([below](#on-a-mac)); outputs `version`, `archive`, `proceed`, `images` | `contents: read`, `packages: read` |
| `publish.yml` | push `:<version>`, move the channel, attest its build provenance (`attest: false` skips it, for a private repository on GitHub Free or Team); for a release, first tag each component image `bundle-<version>` | `contents: read`, `packages: write`, `id-token: write`, `attestations: write` |
| `github-release.yml` | for a release, create the tag's GitHub release: the version's CHANGELOG section as notes, the signed archive attached | `contents: write` |
| `retention.yml` | keep the last dev versions and drop untagged ones | a token secret that may delete package versions |

They are not nested: a product's workflow calls each as a job, so every
permission it grants is visible where it is granted.

Each published bundle carries signed build provenance, which names the
repository, commit and workflow run that built it. Anyone can check it, beside
the minisign signature morzer checks:

```sh
gh attestation verify oci://ghcr.io/<owner>/<repository>:<version> --owner <owner>
```

### A product's callers

Pin the workflows to a release tag (or its commit). `RUNS_ON` is a repository
variable naming the runner label; without it jobs run on `ubuntu-24.04`. Every
job has a `timeout-minutes`, so one a self-hosted runner hangs fails within the
hour instead of holding the concurrency group, and every run queued behind it,
for GitHub's six.

```yaml
# .github/workflows/main.yml -- the dev channel
name: main
on:
  repository_dispatch:
    types: [component-published]
  push:
    branches: [main]
    paths: [bundle/**, components.yaml]
  workflow_dispatch:
  schedule:
    - cron: "23 */6 * * *"
permissions: {}
concurrency:
  group: main-bundle
  cancel-in-progress: false
jobs:
  pin:
    permissions: { contents: write, packages: read }
    uses: morzecrew/bundle-ci/.github/workflows/pin.yml@v0.16.1
    with:
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
  bundle:
    needs: pin
    permissions: { contents: read, packages: read }
    uses: morzecrew/bundle-ci/.github/workflows/bundle.yml@v0.16.1
    with:
      ref: ${{ needs.pin.outputs.sha }}
      channel: main
      signing: dev
      on-existing: skip # nothing moved since the last run
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
      operator-secrets: admin_password
      dev-pubkey: ${{ vars.MINISIGN_DEV_PUBKEY }}
    secrets:
      minisign-key: ${{ secrets.MINISIGN_DEV_KEY }}
  publish:
    needs: [pin, bundle]
    if: needs.bundle.outputs.proceed == 'true'
    permissions: { contents: read, packages: write, id-token: write, attestations: write }
    uses: morzecrew/bundle-ci/.github/workflows/publish.yml@v0.16.1
    with:
      version: ${{ needs.bundle.outputs.version }}
      archive: ${{ needs.bundle.outputs.archive }}
      channel: main
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
```

```yaml
# .github/workflows/release.yml -- the stable channel
name: release
on:
  push:
    tags: ["v*"]
permissions: {}
concurrency:
  group: release-${{ github.ref }}
  cancel-in-progress: false
jobs:
  guard:
    permissions: { contents: read }
    uses: morzecrew/bundle-ci/.github/workflows/guard.yml@v0.16.1
    with:
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
  bundle:
    needs: guard
    permissions: { contents: read, packages: read }
    uses: morzecrew/bundle-ci/.github/workflows/bundle.yml@v0.16.1
    with:
      ref: ${{ github.sha }}
      version: ${{ needs.guard.outputs.version }}
      pin: release
      channel: stable
      signing: release
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
      operator-secrets: admin_password
      release-pubkey: ${{ vars.MINISIGN_RELEASE_PUBKEY }}
    secrets:
      minisign-key: ${{ secrets.MINISIGN_RELEASE_KEY }}
  publish:
    needs: bundle
    if: needs.bundle.outputs.proceed == 'true'
    permissions: { contents: read, packages: write, id-token: write, attestations: write }
    uses: morzecrew/bundle-ci/.github/workflows/publish.yml@v0.16.1
    with:
      version: ${{ needs.bundle.outputs.version }}
      archive: ${{ needs.bundle.outputs.archive }}
      channel: stable
      images: ${{ needs.bundle.outputs.images }}
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
  github-release:
    needs: [bundle, publish]
    permissions: { contents: write }
    uses: morzecrew/bundle-ci/.github/workflows/github-release.yml@v0.16.1
    with:
      version: ${{ needs.bundle.outputs.version }}
      archive: ${{ needs.bundle.outputs.archive }}
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
```

```yaml
# .github/workflows/pr.yml -- built and smoke-tested, never published
name: pr
on:
  pull_request:
permissions: {}
concurrency:
  group: pr-${{ github.event.pull_request.number }}
  cancel-in-progress: true
jobs:
  bundle:
    permissions: { contents: read, packages: read }
    uses: morzecrew/bundle-ci/.github/workflows/bundle.yml@v0.16.1
    with:
      ref: ${{ github.sha }}
      version: 0.0.0-pr.${{ github.event.pull_request.number }}
      pin: dev
      signing: ephemeral
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
      operator-secrets: admin_password
      # smoke-update installs the published :main first, trusting this key.
      dev-pubkey: ${{ vars.MINISIGN_DEV_PUBKEY }}
```

```yaml
# .github/workflows/retention.yml
name: retention
on:
  schedule:
    - cron: "41 3 * * *"
  workflow_dispatch:
permissions: {}
jobs:
  retention:
    permissions: {}
    uses: morzecrew/bundle-ci/.github/workflows/retention.yml@v0.16.1
    with:
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
    secrets:
      token: ${{ secrets.GH_PAT }}
```

A key every branch's workflow can read signs whatever any branch builds. To
keep the release key to release tags, hold `MINISIGN_RELEASE_KEY` in an
environment whose deployment rule allows `v*` tags alone, and give its name to
`bundle.yml` as `environment` in the release workflow; `secrets:` still passes
the key by name, as above. `retention.yml` takes `environment` too, for a token
held in one that allows `main`.

A bundle can carry an ML-DSA-65 signature beside minisign's, which morzer
checks where an installation trusts the key (`morzer release trust add`, or
`--signing-key` at `init`). Make the key with `morzer release key generate
<path>` (morzer 0.25.0 or later), which prints its public key, and pass both
halves beside the minisign ones:

```yaml
      dev-mldsa-pubkey: ${{ vars.MLDSA_DEV_PUBKEY }}
    secrets:
      minisign-key: ${{ secrets.MINISIGN_DEV_KEY }}
      mldsa-key: ${{ secrets.MLDSA_DEV_KEY }}
```

The build then signs with `morzer release sign`, both keys, and verifies the
result with both public keys. `smoke-install` installs with both, so a bad
ML-DSA signature fails it (morzer 0.25 checks one that is there, and doesn't
yet require one). One half without the other fails the build. A pull request's
build, signed by throwaway keys, has an ML-DSA one too where `morzer-version`
is 0.25.0 or later.

### `bundle.yml`'s inputs

| Input | Default | |
|---|---|---|
| `ref` | — | the product commit to build |
| `version` | the dev version | `0.0.0-pr.N` for a pull request, `X.Y.Z` for a release; empty takes `scripts/version.sh`'s `<next-patch>-dev.<n>.g<sha>` of the last commit that changed `version-paths` |
| `version-paths` | `bundle` | the paths whose last commit names the dev version; a product in one repository adds its code's |
| `pin` | `none` | `dev` pins every component's `main`; `release` promotes the committed pins as `bundle-<version>`; `promote` promotes the pins of the dev bundle the commit was published as ([below](#a-product-in-one-repository)) |
| `channel` | — | `main` or `stable`: what `smoke-update` updates from, and whether a published version is refused |
| `signing` | — | `dev`, `release`, or `ephemeral` (a key made in the job) |
| `on-existing` | `fail` | `skip` ends the run quietly when the version is already published |
| `components` | `backend migrations frontend` | the `images:` keys `pin` moves |
| `schema-image` | `migrations` | the key whose image's label is the schema the release produces; empty when none |
| `schema-label` | `tech.morze.<metadata.name>.schema` | that label |
| `operator-secrets` | — | secrets only an operator sets; the smoke install sets each from random |
| `init-args` | — | what each smoke install adds to `morzer init`, split on whitespace: `--domain`, a `--set` for each parameter with no default, which `init` refuses without; a `--set` the installed release does not declare is left out, so a parameter the new release drops can stay for the published one |
| `health-port`, `probe-paths` | `8081`, `/__platform_healthz /health` | what a probe asks the edge's loopback port for; empty `probe-paths` for a bundle that serves no HTTP, which leaves its manifest's health checks, run at every apply |
| `smoke-hooks` | `.github/smoke.d` | the product's smoke hooks |
| `smoke-platform` | `linux` | where the smoke tests install, space-separated: `darwin` smoke-tests the bundle on a Mac, in place of the rigs, and `linux darwin` in both, for a release that runs on both ([below](#on-a-mac)); a Mac needs `morzer-version` 0.24.0 or later |
| `smoke-hooks-darwin` | `smoke-hooks` | the Mac's smoke hooks, laid out as `smoke-hooks` |
| `smoke-update` | `true` | `false` skips `smoke-update`, for a release that can't be updated to in place, such as one that renames a parameter with no default, and is installed again instead; set it back once that release is published to the channel `smoke-update` reads |
| `dev-pubkey`, `release-pubkey` | — | the public keys the dev and release builds are verified with, and `smoke-update` trusts the published bundle by |
| `dev-mldsa-pubkey`, `release-mldsa-pubkey` | — | the ML-DSA-65 public keys (`mldsa65:…`) of the dev and release builds: with the `mldsa-key` secret, each build carries an ML-DSA signature too ([above](#a-products-callers)); needs `morzer-version` 0.25.0 or later |
| `ship-pubkey` | `false` | ship the public half of the key the build signs with as the bundle's `minisign.pub`, so `morzer init` given no key can trust a release on first use; needs `morzer-version` 0.15.0 or later. Each channel ships its own key, ephemeral, dev or release, so a bundle never carries one its signature doesn't match: don't commit a `minisign.pub` of your own |
| `image-cache` | `true` | on a self-hosted runner, load the pinned images from the runner's cache (below) |
| `container-options` | `--dns 1.1.1.1 --dns 8.8.8.8` | Docker options for the job's container, as for every workflow with one (`guard`, `pin`, `publish`, `retention` too): public resolvers, since the runner's have failed inside job containers; empty for the runner's own, on a self-hosted runner with internal DNS only |
| `morzer-version` | this release's pin | the morzer release the build and the rigs install, 0.13.0 or later, verified by its signature as the pin is |
| `environment` | — | the GitHub environment the build job, the one that signs, runs in, whose secrets it then reads (above); empty for none |

### The image cache

A smoke job's rig starts empty, and pulling every image a bundle pins took most
of its time, over a link that drops connections. On a self-hosted runner each
smoke job instead:

1. lists the archive's pins in the rig (`smoke.sh pins`);
2. copies each one the runner has not seen into `~/.cache/bundle-ci/oci`, an
   OCI layout per repository and digest, with `oras` and up to 4 tries. For a
   multi-platform index it keeps the index and every manifest it lists, but only
   `linux/amd64`'s layers (`IMAGE_CACHE_PLATFORM`), half of what a full copy
   would hold;
3. loads every cached pin into the rig at once, an index's for its one platform,
   each tried twice. Named
   `repo@sha256:<hex>`, a loaded image answers `docker image inspect <pin>`, and
   `docker create --pull never <pin>` uses it, so neither `smoke.sh` nor morzer
   pulls it;
4. prunes entries no job used for 14 days.

A copy that fails 4 times, or a load that fails twice, is left to the rig's own
retried pull: the cache makes a job faster, never one that fails. Entries fill
through a temporary directory renamed into place, under a lock beside each
(`flock`, where the runner has it), so jobs sharing a runner's disk never see
half of one, nor copy one twice. The
cache holds the private images the bundles pin, readable by the runner's user:
a self-hosted runner is trusted with them already, as it pulls them. A hosted
runner starts empty, so its rigs pull directly; `image-cache: false` makes a
self-hosted one do the same.

### Smoke hooks

`smoke-install` installs the bundle in the rig and probes it, copies the
`smoke-hooks` directory whole to `/rig/smoke.d`, then runs each top-level `*.sh`
there in name order, as root, each followed by a probe. Anything else in the
directory, such as a `lib/` of the product's helpers, is there for a hook to
source. A hook starts with `. /rig/smoke-lib.sh`, which gives it:

- `SMOKE_PROJECT`, the Compose project (the manifest's
  `runtimes.compose.options.project`, else `metadata.name`);
- `service_container <service>`, the running container of a service;
- `die`, `random` and `probe`.

```bash
# .github/smoke.d/10-task.sh
. /rig/smoke-lib.sh
sudo morzer task list
sudo morzer --verbose task run repair
```

A hook is the product's own code and runs as root; it never prints a secret.

#### Waves

Each `wave-*/` directory in `smoke-hooks` is a `smoke-install` job of its own,
named `smoke-install (wave-…)`, and the waves run side by side: the run takes
the longest wave, not the sum. Each wave installs in a fresh rig, runs the
top-level hooks, then its own `*.sh` in name order, each followed by a probe.
Top-level hooks are the setup every wave needs, such as clients the wave's
hooks connect through; a wave's hook needs nothing from another wave. With no
`wave-*/`, one `smoke-install` runs every hook, as before.

```text
.github/smoke.d/
├── 10-clients.sh          # every wave
├── wave-transports/
│   ├── 15-xhttp.sh
│   └── 17-mkcp.sh
└── wave-upstreams/
    └── 36-upstreams.sh
```

`rehearse.sh` runs the waves one after another in one rig, so a wave's hooks
leave the installation as they found it.

`pre-apply/*.sh` in the same directory run earlier, inside `smoke.sh install`:
after `morzer init` and the operator secrets, before the first `apply`, in
name order. A failing one stops the install. They give the rig what a real
machine has before its first apply and a rig does not: a service the product
reaches, a value only the rig knows. What `init` itself refuses without, a
domain or a parameter with no default, goes in `init-args`.

```bash
# .github/smoke.d/pre-apply/10-rig.sh
. /rig/smoke-lib.sh
sudo docker run -d --name rig-mail -p 2525:25 <a mail sink>
sudo morzer config set smtp_host="$(ip -4 -o addr show docker0 | awk '{ sub("/.*", "", $4); print $4 }')"
```

They also run when `smoke-update` installs the published bundle, so they must
fit it as well as the new one.

#### On a Mac

A bundle on morzer's `launchd` runtime can't install in a Linux rig. With
`smoke-platform: darwin`, `smoke-install` and `smoke-update` don't run:
`smoke-install-darwin` installs the archive on a GitHub-hosted Apple-silicon
Mac (`macos-15`), which has no Docker and allows `sudo`, one job per wave as
above. A release that runs Compose on Linux and launchd on a Mac (morzer
0.25.0's `runs_on`) takes `smoke-platform: linux darwin`, and both run. The
Mac runs the hooks in `smoke-hooks-darwin` when it is set, its waves its own,
since a rig's hooks reach for Docker. `publish.yml` waits for it
as it waits for the rigs, since the caller's publish needs the bundle job.

1. minisign, morzer (`morzer-version`) and sops for `darwin/arm64` go into
   `/usr/local/bin`, each checked as on Linux, morzer by its signature. The job
   makes that directory root's first: the hosted image makes it the runner's,
   and root runs a tool only from a directory only root can change.
2. `smoke.sh install` runs as in a rig, with `init-args`, `operator-secrets`
   and the `pre-apply/*.sh` hooks, but pulls nothing, as morzer fetches each
   service's payload itself, with no registry login, so a payload's image is
   public; and it adds `--allow-unencrypted-disk`: a hosted Mac's disk is not
   FileVault's.
3. `apply` waits for the services' and the release's health checks, and no
   probe follows: there is no health port to ask. `morzer status` and
   `morzer doctor` follow the install and each hook instead, and any check
   that fails fails the job, but `secrets.disk-encryption`, for the same
   FileVault.

The hooks run on the Mac itself, as the runner's user, who has `sudo`: a Mac's
root volume is read-only, so there is no `/rig`. A hook sources
`"${SMOKE_LIB}"`, which gives it `die` and `random`, and `SMOKE_HOOKS` names
the directory. A pre-apply hook gives the Mac what the rig's give a rig, without
Docker: a stand-in for a server the release's health check reaches, as a
process left running for the rest of the job. A release that changes the Mac's
network, a pf kill switch say, needs a pre-apply hook that lets the runner's
own connections through first, or the job loses GitHub once `apply` starts it.

The install has 20 minutes, within the job's 30, so an `apply` that waits out
its health checks fails the step rather than the job's time. On a failure,
`morzer status` and `morzer logs` follow, and then `diagnose` in the hooks'
directory when it is executable, for what the hooks started beside the
installation: a stand-in's logs, say. It is not a `*.sh`, which would run as a
hook.

There is no `smoke-update` on a Mac: it would need oras on the Mac and a
tamper check its tools run, and the first release has nothing published to
update from. `health-port`, `probe-paths`, `image-cache` and `smoke-update` do
nothing there.

### Rehearsing on a workstation

`scripts/rehearse.sh` runs what the smoke jobs prove, against the working
tree: it installs a published bundle in a `<project>-rehearsal` rig, runs the
smoke hooks, updates to the tree's `bundle/`, and rolls back. Run it from the
product's root, with `oras` logged in to ghcr:

```console
git clone https://github.com/morzecrew/bundle-ci ~/bundle-ci
cd <product>
REHEARSE_PUBKEY="$(gh variable get MINISIGN_DEV_PUBKEY)" \
REHEARSE_OPERATOR_SECRETS=admin_password \
  bash ~/bundle-ci/scripts/rehearse.sh            # from the product's :main
bash ~/bundle-ci/scripts/rehearse.sh --from <ref> # from another published bundle
bash ~/bundle-ci/scripts/rehearse.sh --keep       # leave the rig for inspection
```

No registry credential enters the rig: the workstation's `oras` copies every
image either manifest pins into it. A `GITHUB_TOKEN` you set
(`GITHUB_TOKEN=$(gh auth token) bash ~/bundle-ci/scripts/rehearse.sh`) goes to
the one command that downloads the tools from GitHub releases, and to nothing
else in the rig.

### Releasing a product

A release promotes a dev build: it ships the component digests the dev channel
committed (or, in one repository, pinned in its dev bundle), and `publish.yml`
tags each image `bundle-<version>`, which a
retention that deletes a version only when every tag matches (as
`snok/container-retention-policy` v3 does) never selects. The tag needs the
product repository to hold the **Write** role under each component package's
**Package settings → Manage Actions access**. Tag the commit the dev VM runs:

```console
git tag vA.B.C <commit> && git push origin vA.B.C
```

Seal the version's CHANGELOG section first: `github-release.yml` takes the
notes from `## [A.B.C]` and refuses a tag without one, after the bundle is
published.

### A product in one repository

When a product's code lives beside its bundle, one repository builds both, and
nothing commits pins back to it:

- `main.yml` builds the code's image with `component-image.yml`, then calls
  `bundle.yml` with `pin: dev`, which resolves the image's `main` in the job
  and commits nothing. The concurrency group makes `main` this run's build, or
  the last one when the code did not change. `version-paths` names the code's
  paths beside `bundle`, so a commit to the code is a new dev version.
- `release.yml` passes `pin: promote`. The release reads the digests from the
  dev bundle its commit was published as (`:<dev version>`, named as before the
  tag existed), and `publish.yml` tags them `bundle-<version>`; the image is
  never rebuilt. `retention.yml` keeps the last 5 dev versions, so a release
  of an older commit is refused: release a newer one.
- `bundle/manifest.yaml` commits the code's image as `repo:main@sha256:000…0`,
  a placeholder only CI fills in. The image is a package of its own, since the
  bundle takes the repository's name.
- A pull request's bundle pins the image `main` points at, not one built from
  the pull request.

```yaml
# .github/workflows/main.yml -- the code's image, then the dev channel
name: main
on:
  push:
    branches: [main]
  workflow_dispatch:
  schedule:
    - cron: "23 */6 * * *"
permissions: {}
concurrency:
  group: main-bundle
  cancel-in-progress: false
jobs:
  image:
    permissions: { contents: write, packages: write, pull-requests: read }
    uses: morzecrew/bundle-ci/.github/workflows/component-image.yml@v0.16.1
    with:
      component: app
      schema-label: tech.morze.demo.schema
      schema-dir: app/migrations
      images: >-
        [{"name": "app", "image": "demo-app", "context": ".", "file": "containers/app/Dockerfile",
          "paths": ["app/**", "containers/app/**"]}]
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
  bundle:
    needs: image
    permissions: { contents: read, packages: read }
    uses: morzecrew/bundle-ci/.github/workflows/bundle.yml@v0.16.1
    with:
      ref: ${{ github.sha }}
      pin: dev
      version-paths: bundle app containers/app
      components: app
      schema-image: app
      channel: main
      signing: dev
      on-existing: skip # nothing moved since the last run
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
      dev-pubkey: ${{ vars.MINISIGN_DEV_PUBKEY }}
    secrets:
      minisign-key: ${{ secrets.MINISIGN_DEV_KEY }}
  publish:
    needs: bundle
    if: needs.bundle.outputs.proceed == 'true'
    permissions: { contents: read, packages: write, id-token: write, attestations: write }
    uses: morzecrew/bundle-ci/.github/workflows/publish.yml@v0.16.1
    with:
      version: ${{ needs.bundle.outputs.version }}
      archive: ${{ needs.bundle.outputs.archive }}
      channel: main
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
```

`release.yml` is the one above with these inputs to `bundle.yml`, and
`pr.yml` the one above with `components` and `schema-image`:

```yaml
      pin: promote
      version-paths: bundle app containers/app
      components: app
      schema-image: app
```

`component-retention.yml` keeps the image's package beside the bundle's.

### A second bundle in one repository

A repository can publish another bundle beside `bundle/`, such as a small
companion product that runs on other machines. Each bundle has its own callers
(`<name>-main.yml`, `<name>-release.yml`, `<name>-pr.yml`), which set these
inputs wherever the workflow they call takes one:

| Input | `bundle/` (the defaults) | the second bundle, e.g. |
|---|---|---|
| `bundle-dir` (`bundle.yml`) | `bundle` | `canary` |
| `version-paths` (`bundle.yml`) | `bundle` | `canary` |
| `package` (`bundle.yml`, `publish.yml`, `retention.yml`) | the repository's name | `dotdash-canary` |
| `tag-prefix` (`bundle.yml`, `guard.yml`) | `v` | `canary-v`, or `v` to release with the first |
| `smoke-hooks` (`bundle.yml`) | `.github/smoke.d` | `.github/canary-smoke.d` |
| `artifact` (`bundle.yml`, `publish.yml`, `github-release.yml`) | `bundle` | `bundle-canary`, needed only when one workflow run builds both bundles |

Released with the first bundle, it keeps `tag-prefix: v` and its
`<name>-release.yml` triggers on `v*` as well: one tag publishes both at one
version, and both `github-release.yml` jobs attach to one GitHub release.
Released on its own, its releases are tags `canary-vX.Y.Z`, which the first
bundle's `release.yml` (`tags: ["v*"]`) never sees; a dev version counts from
the nearest tag with its own prefix, so it needs its own seed: tag the initial
commit `canary-v0.0.0` too, and give `github-release.yml` its own `changelog`.
The two bundles share the repository's signing keys. `pin.yml` pins only
`bundle/`.

## A component repository

A repository whose images a bundle pins calls two workflows:

| Workflow | Job | Needs |
|---|---|---|
| `component-image.yml` | build the images whose paths changed; on `main` push `main` and `sha-<commit>` and tell the bundle repository; on a `vX.Y.Z` tag push `X.Y.Z` and create the GitHub release from the CHANGELOG; on a pull request build only | `contents: write`, `packages: write`, `pull-requests: read` |
| `component-retention.yml` | keep the last commit builds and the newest untagged version | a token secret that may delete package versions |

```yaml
# .github/workflows/build-and-push.yml
name: build-and-push
on:
  push:
    branches: [main]
    tags: ["v*.*.*"]
  pull_request:
    branches: [main]
  workflow_dispatch:
  schedule:
    - cron: "17 * * * *"
permissions: {}
concurrency:
  group: images-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  images:
    permissions: { contents: write, packages: write, pull-requests: read }
    uses: morzecrew/bundle-ci/.github/workflows/component-image.yml@v0.16.1
    with:
      component: backend
      bundle-repo: demo-standalone
      schema-label: tech.morze.demo.schema
      images: >-
        [
          {"name": "backend", "image": "demo-backend", "context": ".", "file": "containers/app/Dockerfile",
           "build-arg-prefix": "APP__", "paths": ["app/**", "containers/app/**", ".github/workflows/build-and-push.yml"]},
          {"name": "migrations", "image": "demo-migrations", "context": ".", "file": "containers/flyway/Dockerfile",
           "target": "sql", "paths": ["db/**", "containers/flyway/**", ".github/workflows/build-and-push.yml"]}
        ]
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-24.04' }}
      app-id: ${{ vars.RELEASE_BOT_APP_ID }}
    secrets:
      app-private-key: ${{ secrets.RELEASE_BOT_PRIVATE_KEY }}
```

```yaml
# .github/workflows/retention-policy.yaml
name: retention
on:
  schedule:
    - cron: "0 0 * * *"
  workflow_dispatch:
permissions: {}
jobs:
  retention:
    permissions: {}
    uses: morzecrew/bundle-ci/.github/workflows/component-retention.yml@v0.16.1
    with:
      images: demo-backend demo-migrations
      runs-on: ${{ vars.RUNS_ON || 'ubuntu-latest' }}
    secrets:
      token: ${{ secrets.GH_PAT }}
```

`component-image.yml`'s inputs:

| Input | Default | |
|---|---|---|
| `images` | — | a JSON array of `{name, image, context, file, target?, build-arg-prefix?, paths}`. `image` is the package under the repository's owner; `paths` are the globs whose change rebuilds it (`!` excludes); `build-arg-prefix` names the build args `<prefix>VERSION` (`main` or `X.Y.Z`), `<prefix>BUILD_ID` (the short sha) and `<prefix>GIT_SHA` |
| `component` | — | its name in the dispatch the bundle repository receives |
| `bundle-repo` | — | the bundle repository under the same owner to tell when `main` moves |
| `schema-label`, `schema-dir` | —, `db/migrations/postgres` | a label every image carries with the highest versioned migration in `schema-dir` (`<n>__*.sql`), the schema a bundle declares |
| `tag-version-command` | — | a command printing the version a release tag must name, such as `jq -r .version package.json` |
| `platforms` | `linux/amd64` | what to build for |
| `app-id` | — | the GitHub App whose token dispatches to the bundle repository; without it the bundle picks the images up on its schedule |

A push to `main` rebuilds each image whose `paths` changed since the commit
its `main` was built from, which the image's `org.opencontainers.image.revision`
label names, so a build that failed or was cancelled is caught up by the next
push. An image without a `main`, or one built from a commit outside `main`'s
history, is rebuilt; a re-run of an older push rebuilds nothing. There the
`paths` are git glob pathspecs, which read `dir/**` and a file's path as a pull
request's filter does.

A scheduled run does the same on `main`, so a build that hung or was cancelled
is caught up by the next tick rather than the next push; when every image's
`main` is current it costs a checkout and one registry lookup per image, and
builds nothing. A manual run (`workflow_dispatch`) still rebuilds every image.

The images are plain manifests (`provenance: false`): an attestation would
wrap one in an index whose entries are untagged, which the untagged rule would
delete from under the tag. A component's own release (`vX.Y.Z`) is optional: a
bundle release promotes the `main` builds its dev channel ran.

## Releasing bundle-ci

A called workflow cannot see its own ref, so each one checks bundle-ci out at
`bundle-ci-ref`, whose default names the release. A release:

1. sets every `default: ... # bundle-ci-ref:` line to the coming tag, and seals
   the CHANGELOG, in one pull request (CI refuses defaults that differ):

   ```console
   sed -i -E 's/^( +default: )[^ ]+( # bundle-ci-ref:)/\1vX.Y.Z\2/' .github/workflows/*.yml
   ```

2. tags the merge commit `vX.Y.Z`. `release.yml` refuses a tag that is not on
   `main` or whose defaults name anything else (delete it and release again),
   and otherwise creates the GitHub release with the version's CHANGELOG
   section as its notes.

A caller pinned to `@vX.Y.Z` then runs vX.Y.Z's scripts. To try an unreleased
commit, call the workflows at that commit and pass `bundle-ci-ref` the same
commit.

## Working on bundle-ci

```console
bash tests/pin/run.sh       # needs mikefarah's yq
bash tests/version/run.sh
bash tests/smoke/run.sh     # needs zstd
bash tests/cache/run.sh     # needs mikefarah's yq
bash tests/changed/run.sh   # needs jq
shellcheck -x scripts/*.sh tests/*/*.sh
```

Commits and pull request titles follow `gitmoji-conventional`, and CHANGELOG
entries `keep-a-changelog`: the skills are in `.agents/skills` (`.claude/skills`
links there), installed with `npx skills` and recorded in `skills-lock.json`,
and CI runs their checkers.

This repository is public. Its own CI runs on GitHub-hosted runners only, and
nothing here names a private repository or image: every product name arrives as
an input.
