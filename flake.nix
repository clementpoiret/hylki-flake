{
  description = "Hylki, a GNOME-native email client";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    {
      self,
      nixpkgs,
    }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [
        "x86_64-linux"
        "aarch64-linux"
      ];
    in
    {
      packages = forAllSystems (system: {
        hylki = nixpkgs.legacyPackages.${system}.callPackage ./package.nix { };
        default = self.packages.${system}.hylki;
      });

      checks = forAllSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          inherit (self.packages.${system}) hylki;
        in
        {
          inherit hylki;
          runtime = import ./tests/runtime.nix { inherit pkgs hylki; };
        }
      );
    };
}
