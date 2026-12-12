# The Haskell and Rust that skg is built with, here in the container
# and on the host alike: docker.nix imports this file, and so does
# nix-jbb (the host's NixOS config), which has this repo as a
# submodule. Both take them from one pinned nixpkgs, so both get the
# very same compilers, at the very same store paths. A build in skg's
# shared folders (target/, dsl/dist-newstyle/) made on one side then
# stays valid on the other, and HLS on the host reads the dsl with
# the GHC the container builds it with.
#
# scripts/update-toolchain-pin.sh moves the pin, to the snapshot the
# host's nixos channel is at. Rebuild both sides after.
let
  toolchainNixpkgsVersion = "27.05pre1139489.a349d4b3ce42";
  toolchainNixpkgsSha256 = "0scsdzqjg8khs2k631gj3xdzhpjy3ix9k059l1gvh9m870cly6zw";

  pkgs =
    if toolchainNixpkgsSha256 == "unset"
    then throw "toolchain.nix has no pin yet: run scripts/update-toolchain-pin.sh"
    else import (builtins.fetchTarball {
      url = "https://releases.nixos.org/nixos/unstable/nixos-${toolchainNixpkgsVersion}/nixexprs.tar.xz";
      sha256 = toolchainNixpkgsSha256;
    }) { };

  # GHC 9.12.4, by its attribute name in nixpkgs.
  ghcVersion = "9124";

  # HLS, for that GHC only (for every GHC it takes far longer). GHC
  # 9.12.4 panics compiling ghcide's profiling libraries (a GHC bug:
  # pprPanic in GHC.Core.Subst; seen 2026-12-12, HLS 2.15), so ghcide
  # is built without them. So is every library built on ghcide, since
  # its profiling build could not find ghcide's: hls-test-utils, and
  # HLS's own. HLS needs none of them. HLS's test suite is skipped.
  # The package has both haskell-language-server and
  # haskell-language-server-wrapper.
  hls =
    let
      inherit (pkgs.haskell.lib.compose) disableLibraryProfiling dontCheck;
      hsPkgs = pkgs.haskell.packages."ghc${ghcVersion}".override {
        overrides = self: super: {
          ghcide = disableLibraryProfiling super.ghcide;
          hls-test-utils = disableLibraryProfiling super.hls-test-utils;
          haskell-language-server =
            dontCheck (disableLibraryProfiling super.haskell-language-server);
        };
      };
    in hsPkgs.haskell-language-server;
in
{
  # ghc, ghci and runghc, and cabal-install. skg runs a user's herald
  # schemes, Haskell scripts, with runghc, so the libraries such a
  # script imports are put in GHC's own package database here: a
  # script then needs no cabal project. (containers, text and
  # bytestring ship with GHC; aeson, which reads and writes the JSON
  # the server exchanges with the script, does not.) mtl, transformers,
  # free and recursion-schemes are for skg's 'dsl/'. cabal-install is
  # for anything bigger.
  haskell = [
    (pkgs.haskell.packages."ghc${ghcVersion}".ghcWithPackages (hp: with hp; [
      aeson containers text bytestring
      mtl transformers free recursion-schemes ]))
    pkgs.cabal-install
  ];

  # rustc and cargo, and the tools tied to rustc's version: clippy
  # and rustfmt.
  rust = with pkgs; [ rustc cargo clippy rustfmt ];

  # The standard library's source, for rust-analyzer: export it as
  # RUST_SRC_PATH.
  rustSrc = pkgs.rustPlatform.rustLibSrc;

  # Language servers, for an editor: HLS, for the GHC above, and
  # rust-analyzer.
  editor = [ hls pkgs.rust-analyzer ];
}
