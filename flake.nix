{
  description = "Atlas Todo app: the Flutter desktop app, the web app build, and the desktop NixOS & Home Manager modules";

  # The sync server and its NixOS module (services.atlas) are in the core repository: use
  # `github:atlastodo/atlas` as the input for those. This flake re-exports nothing of it; its
  # web-dist is what a services.atlas.staticDir points at (docs/self-hosting.md).

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Flutter 3.50.2 only (spec N-13: 3.50.1 deadlocks under Wayland), from the nixpkgs pull request
    # that updates it (NixOS/nixpkgs#599480). Drop it for nixpkgs' own Flutter once that has 3.50.2.
    nixpkgs-flutter.url = "github:Henry-Hiles/nixpkgs/03eb0ffef169cc27621bf33942b83356592a5727";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-flutter,
    }:
    let
      lib = nixpkgs.lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = lib.genAttrs systems;

      # The CLI's Cargo workspace version, which version:bump keeps in lockstep with the app's
      # pubspec.yaml, so no bump step is needed here.
      version = (builtins.fromTOML (builtins.readFile ./Cargo.toml)).workspace.package.version;

      # Adds atlas-web-dist and atlas-desktop to a package set.
      overlay =
        final: _prev:
        let
          flutter = nixpkgs-flutter.legacyPackages.${final.stdenv.hostPlatform.system}.flutter;
        in
        {
          atlas-web-dist = final.callPackage ./nix/packages/flutter-app.nix {
            inherit version flutter;
            targetFlutterPlatform = "web";
          };
          atlas-desktop = final.callPackage ./nix/packages/flutter-app.nix {
            inherit version flutter;
            targetFlutterPlatform = "linux";
          };
        };

      pkgsFor = system: nixpkgs.legacyPackages.${system}.extend overlay;

      # Wraps a module file so its `package` defaults to this flake's build.
      withPackage =
        file: optionPath: name:
        { lib, pkgs, ... }:
        {
          imports = [ file ];
          config = lib.setAttrByPath (optionPath ++ [ "package" ]) (
            lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.${name}
          );
        };
    in
    {
      overlays.default = overlay;

      packages = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          # The Flutter web build with no server baked in: in a browser it suggests the page's
          # origin, so a core server serves it as services.atlas.staticDir.
          web-dist = pkgs.atlas-web-dist;
          # The atlastodo.dev landing site (site/, rendered by Dart).
          site = pkgs.callPackage ./nix/packages/site.nix { };
        }
        # The Flutter Linux app; the core ships its library for x86_64 only.
        // lib.optionalAttrs (system == "x86_64-linux") {
          inherit (pkgs) atlas-desktop;
          default = pkgs.atlas-desktop;
        }
      );

      nixosModules = rec {
        # programs.atlas-desktop
        desktop = withPackage ./nix/desktop-nixos-module.nix [
          "programs"
          "atlas-desktop"
        ] "atlas-desktop";
        atlas-desktop = desktop;
        default = desktop;
      };

      homeManagerModules = rec {
        desktop = withPackage ./nix/desktop-home-manager-module.nix [
          "programs"
          "atlas-desktop"
        ] "atlas-desktop";
        atlas-desktop = desktop;
        default = desktop;
      };

      checks = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          inherit (self.packages.${system}) web-dist site;
        }
        // lib.optionalAttrs (system == "x86_64-linux") {
          inherit (self.packages.${system}) atlas-desktop;

          home-manager-module-eval =
            let
              eval = lib.evalModules {
                specialArgs = { inherit pkgs; };
                modules = [
                  {
                    options.home.packages = lib.mkOption {
                      type = lib.types.listOf lib.types.package;
                      default = [ ];
                    };
                  }
                  self.homeManagerModules.default
                  { programs.atlas-desktop.enable = true; }
                ];
              };
            in
            pkgs.runCommand "hm-module-eval-test" { } ''
              echo "HM Desktop package: ${builtins.elemAt eval.config.home.packages 0}"
              touch "$out"
            '';
        }
      );
    };
}
