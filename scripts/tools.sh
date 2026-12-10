#!/usr/bin/env bash
#
# Install the tools a workflow job names, each pinned by version and checked
# before it is installed: morzer by its release's minisign signature and
# checksum, the rest by a sha256 read off each release (age and minisign
# publish no checksum file: their pins are the archives' hashes on
# 2026-10-24), and zstd by its Ubuntu 24.04 package version. linux/amd64, and
# on a Mac darwin/arm64's minisign, morzer and sops alone, for a bundle made
# for one (bundle.yml's smoke-install-darwin).
#
#   bash scripts/tools.sh minisign zstd morzer
#
# Tools install in the order given; morzer needs minisign and zstd first.
set -euo pipefail

# MORZER_VERSION picks another morzer release, 0.13.0 or later: smoke.sh
# updates with --allow-older, which 0.13.0 added.
MORZER=${MORZER_VERSION:-0.13.0}
# `morzer.pub` at the root of morzecrew/morzer, as its install.sh carries it.
MORZER_PUBKEY=RWRS3ZHbN8tEYuF9Se2e+JzQMiUCoLbABbJtzSxBThI/U4Bhw+AR+IbQ
MINISIGN=0.12
MINISIGN_SHA256=9a599b48ba6eb7b1e80f12f36b94ceca7c00b7a5173c95c3efc88d9822957e73
MINISIGN_MACOS_SHA256=89000b19535765f9cffc65a65d64a820f433ef6db8020667f7570e06bf6aac63
ZSTD=1.5.5+dfsg2-2ubuntu0.1
ORAS=1.3.5
ORAS_SHA256=f48a73ea6d026a862c3919fc773da9a8c86fc259c2c737d5baed3b8b9614ad22
SOPS=3.13.3
SOPS_SHA256=e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b
SOPS_DARWIN_SHA256=b97c0d434aab577dc40310e8d22ff9e45eef4c80638ab978daae9b4681c59286
AGE=1.2.1
AGE_SHA256=7df45a6cc87d4da11cc03a539a7470c15b1041ab2b396af088fe9990f7c79d50
YQ=4.54.1
YQ_SHA256=8e34fc298390875de416e6a4afcb8cabeceb25d9aa8506c1a2f9353cf702ea5f

gh=https://github.com
case "$(uname -s)" in
Darwin) os=darwin arch=arm64 ;;
*) os=linux arch=amd64 ;;
esac
work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
cd "${work}"

# GitHub release downloads, authenticated when the caller hands over a token
# (GITHUB_TOKEN, or GH_TOKEN): anonymous ones have failed for hours with 504
# while authenticated ones went through, and they share a lower rate limit.
# curl does not send the header on to the host GitHub redirects the download
# to. Every file is still checked as before.
token=${GITHUB_TOKEN:-${GH_TOKEN:-}}
auth=()
[ -z "${token}" ] || auth=(-H "Authorization: Bearer ${token}")
fetch() { # <url> [file]
	curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors ${auth[@]+"${auth[@]}"} -o "${2:-${1##*/}}" "$1"
}

sha256() { # sha256sum's arguments; a Mac has shasum
	if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

check() { # <sha256> <file>
	echo "$1  $2" | sha256 -c -
}

# A job container runs as root, where `sudo` may not be installed; a
# workstation runs this script as an ordinary user, where it is.
as_root() {
	if [ "$(id -u)" -eq 0 ]; then
		"$@"
	else
		sudo "$@"
	fi
}

# Where the binaries go: /usr/local/bin, or `BIN_DIR`, a directory the job
# owns, such as `${RUNNER_TEMP}/bin` on a shared runner's host, where the
# runner's user has no sudo. A tool installed first is on PATH for the next.
bin_dir=${BIN_DIR:-/usr/local/bin}
[ -n "${BIN_DIR:-}" ] && mkdir -p "${bin_dir}"
PATH="${bin_dir}:${PATH}"

put() { # <file>...
	if [ -w "${bin_dir}" ]; then
		install -m 0755 "$@" "${bin_dir}/"
	else
		as_root install -m 0755 "$@" "${bin_dir}/"
	fi
}

if ! [[ ${MORZER} =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
	[ "$(printf '%s\n' 0.13.0 "${MORZER}" | sort -V | head -1)" != 0.13.0 ]; then
	echo "tools.sh: MORZER_VERSION must be a morzer release X.Y.Z, 0.13.0 or later, not '${MORZER}'" >&2
	exit 2
fi

for tool in "$@"; do
	case "${os}/${tool}" in
	linux/minisign)
		fetch "${gh}/jedisct1/minisign/releases/download/${MINISIGN}/minisign-${MINISIGN}-linux.tar.gz"
		check "${MINISIGN_SHA256}" "minisign-${MINISIGN}-linux.tar.gz"
		tar -xzf "minisign-${MINISIGN}-linux.tar.gz" minisign-linux/x86_64/minisign
		put minisign-linux/x86_64/minisign
		;;
	darwin/minisign)
		fetch "${gh}/jedisct1/minisign/releases/download/${MINISIGN}/minisign-${MINISIGN}-macos.zip"
		check "${MINISIGN_MACOS_SHA256}" "minisign-${MINISIGN}-macos.zip"
		unzip -q "minisign-${MINISIGN}-macos.zip" minisign
		put minisign
		;;
	linux/zstd)
		as_root apt-get update -qq
		as_root apt-get install -y -qq --no-install-recommends "zstd=${ZSTD}"
		;;
	*/morzer)
		base="${gh}/morzecrew/morzer/releases/download/v${MORZER}"
		archive="morzer_${MORZER}_${os}_${arch}.tar.zst"
		fetch "${base}/${archive}"
		fetch "${base}/SHA256SUMS"
		fetch "${base}/SHA256SUMS.minisig"
		minisign -Vm SHA256SUMS -P "${MORZER_PUBKEY}"
		grep " ${archive}\$" SHA256SUMS | sha256 -c -
		# zstd piped, as a Mac's tar has no --zstd.
		zstd -dc "${archive}" | tar -xf - morzer
		put morzer
		;;
	linux/oras)
		fetch "${gh}/oras-project/oras/releases/download/v${ORAS}/oras_${ORAS}_linux_amd64.tar.gz"
		check "${ORAS_SHA256}" "oras_${ORAS}_linux_amd64.tar.gz"
		tar -xzf "oras_${ORAS}_linux_amd64.tar.gz" oras
		put oras
		;;
	linux/sops)
		fetch "${gh}/getsops/sops/releases/download/v${SOPS}/sops-v${SOPS}.linux.amd64" sops
		check "${SOPS_SHA256}" sops
		put sops
		;;
	darwin/sops)
		fetch "${gh}/getsops/sops/releases/download/v${SOPS}/sops-v${SOPS}.darwin.arm64" sops
		check "${SOPS_DARWIN_SHA256}" sops
		put sops
		;;
	linux/age)
		fetch "${gh}/FiloSottile/age/releases/download/v${AGE}/age-v${AGE}-linux-amd64.tar.gz"
		check "${AGE_SHA256}" "age-v${AGE}-linux-amd64.tar.gz"
		tar -xzf "age-v${AGE}-linux-amd64.tar.gz" age/age age/age-keygen
		put age/age age/age-keygen
		;;
	linux/yq)
		fetch "${gh}/mikefarah/yq/releases/download/v${YQ}/yq_linux_amd64" yq
		check "${YQ_SHA256}" yq
		put yq
		;;
	*)
		echo "tools.sh: no ${os} pin for '${tool}'" >&2
		exit 2
		;;
	esac
done
