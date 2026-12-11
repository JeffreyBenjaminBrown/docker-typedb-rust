#!/usr/bin/env bash
# Pin toolchain.nix to the snapshot the host's nixos channel is at now
# (with --update-channel, update the channel first). Run on the host.
# Then rebuild both the image and the host (nix-jbb), so that both have
# the new toolchain. Modeled on nix-jbb's bash/update-kernel-pin.sh.
set -euo pipefail

script_dir="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
toolchain_file="$script_dir/../toolchain.nix"

# Refuse to run if the file no longer has the pin this script owns.
if ! perl -0ne 'exit 1 unless /toolchainNixpkgsVersion = "[^"]+";\n  toolchainNixpkgsSha256 = "[^"]+";/' "$toolchain_file"; then
    echo "could not find the toolchain pin in $toolchain_file" >&2
    exit 1
fi

if [[ "${1:-}" == "--update-channel" ]]; then
    sudo nix-channel --update nixos
fi

channel_url="$(sudo nix-channel --list | awk '
    $1 == "nixos" { url = $2 }
    END {
        if (url == "") exit 1
        print url
    }
')"
case "$channel_url" in
    */nixexprs.tar.xz) tarball_url="$channel_url" ;;
    *)                 tarball_url="${channel_url%/}/nixexprs.tar.xz" ;;
esac

# Channels redirect to immutable releases.nixos.org snapshots. Save that
# target, not the moving channel URL, so the pin cannot drift later.
resolved_url="$(curl --fail --silent --show-error --location --output /dev/null \
    --write-out '%{url_effective}' "$tarball_url")"
if [[ ! "$resolved_url" =~ ^https://releases\.nixos\.org/nixos/unstable/nixos-([^/]+)/nixexprs\.tar\.xz$ ]]; then
    echo "channel did not resolve to a nixos-unstable release tarball: $resolved_url" >&2
    exit 1
fi
version="${BASH_REMATCH[1]}"

sha256="$(nix-prefetch-url --unpack "$resolved_url")"
if [[ ! "$sha256" =~ ^[0-9abcdfghijklmnpqrsvwxyz]{52}$ && ! "$sha256" =~ ^sha256-[A-Za-z0-9+/]+={0,2}$ ]]; then
    echo "unexpected hash from nix-prefetch-url: $sha256" >&2
    exit 1
fi

TOOLCHAIN_VERSION="$version" TOOLCHAIN_SHA256="$sha256" \
    perl -0pi -e '
      my $version = $ENV{TOOLCHAIN_VERSION};
      my $sha256 = $ENV{TOOLCHAIN_SHA256};
      my $count = s{toolchainNixpkgsVersion = "[^"]+";\n  toolchainNixpkgsSha256 = "[^"]+";}
                    {toolchainNixpkgsVersion = "$version";\n  toolchainNixpkgsSha256 = "$sha256";};
      die "expected exactly one toolchain pin, replaced $count\n" unless $count == 1;
    ' "$toolchain_file"

echo "Pinned the toolchain to NixOS $version. Now rebuild the image and the host."
