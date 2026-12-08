# hylki-flake

A Nix flake for [Hylki](https://github.com/hyprlab/hylki), a clean, fast
GNOME-native email client, on x86_64 and aarch64 Linux. It repackages the
official upstream Debian binaries with Nix libraries.

## Usage

Run it without installing:

```sh
nix run github:clementpoiret/hylki-flake
```

To install it on NixOS, add the flake to your system flake's inputs:

```nix
inputs.hylki.url = "github:clementpoiret/hylki-flake";
```

Pass `inputs` to your modules with `specialArgs = { inherit inputs; };`, then
add the package in your NixOS configuration:

```nix
{ inputs, pkgs, ... }:
{
  environment.systemPackages = [
    inputs.hylki.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];
}
```

Password storage needs a Secret Service provider. GNOME already enables
GNOME Keyring; on other desktops, enable `services.gnome.gnome-keyring.enable`
or configure another provider. Evolution Data Server is optional for external
address books (`services.gnome.evolution-data-server.enable = true;`).

The easiest way to connect mail accounts may be through GNOME Online
Accounts: Hylki imports them without asking for server settings again, and
Gmail and Microsoft accounts sign in through it. GNOME sets this up already.
On other desktops, enable the accounts daemon and the keyring:

```nix
services.gnome = {
  gnome-online-accounts.enable = true;
  gnome-keyring.enable = true;
};
```

Then add your accounts in GNOME Settings, which outside GNOME has to be told
it is running there (it comes from `pkgs.gnome-control-center`):

```sh
XDG_CURRENT_DESKTOP=GNOME gnome-control-center online-accounts
```

## Updates

`release.json` pins the upstream release and a SHA-256 for each architecture.
Each day CI checks for a newer stable release and a new `nixos-unstable`
revision. It publishes only the exact pins that passed on both architectures.
CI rejects a downgrade or changed assets for the already-pinned version.

The package trusts Hyprlab's GitHub releases. The hashes verify the downloaded
bytes against the pins; GitHub's release digests do not attest how the binaries
were built. Nix extracts the application files without installing APT sources
or running Debian maintainer scripts.

`nix flake check --print-build-logs` builds the package and tests it in an
offline NixOS VM. The test checks dynamic library resolution, renders a local
HTML message, and verifies a calendar event's time-zone conversion without
the session's `TZDIR`.

To get candidate pins for a manual update, use the same release metadata as CI:

```sh
gh api repos/hyprlab/hylki/releases/latest | jq -e -f .github/release-lock.jq
```

Review the output before updating `release.json`. `nix flake update nixpkgs`
updates the Nix input independently.
