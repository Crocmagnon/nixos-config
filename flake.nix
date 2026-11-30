{
  inputs = {
    # TODO(26.11): nixos-26.11 here, release-26.11 for home-manager and catppuccin (wait for
    # those branches to exist).
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    # BookOrbit (hosts/srv-1/services/bookorbit.nix) : paquet et module NixOS, absents de 26.05.
    # Épinglé sur une révision de nixos-unstable (3.9.0) pour ne pas suivre nixpkgs-unstable, dont
    # la mise à jour déplace aussi d'autres paquets. Monter la révision à la main.
    # TODO(26.11): si 26.11 a services.bookorbit (>= 3.9.0), retirer cette entrée et l'import du
    # module dans bookorbit.nix.
    nixpkgs-bookorbit.url = "github:NixOS/nixpkgs/e713fda5ec9fad59317d86214b1ee646a11896ea";
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    catppuccin = {
      url = "github:catppuccin/nix/release-26.05";
      # Pas de `inputs.nixpkgs.follows` : laisser catppuccin utiliser son nixpkgs
      # épinglé, sinon whiskers/thèmes sont rebuild (cache miss sur catppuccin.cachix.org).
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    downloader = {
      url = "git+https://github.com/Crocmagnon/downloader-go";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    readlist-tagger = {
      url = "github:Crocmagnon/readlist-tagger";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Synchro des liseuses avec Readeck (hosts/srv-1/services/reader-hub.nix).
    reader-hub = {
      url = "github:Crocmagnon/reader-hub";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Serveur KOSync (hosts/srv-1/services/kosync.nix). Épinglé sur une version : seul son
    # nix/package.nix sert, construit avec notre nixpkgs. Monter le tag à la main.
    crosspoint-sync = {
      url = "github:crosspoint-reader/crosspoint-sync/v0.3.0";
      flake = false;
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      disko,
      agenix,
      home-manager,
      downloader,
      readlist-tagger,
      reader-hub,
      nix-index-database,
      ...
    }@inputs:
    let
      mkHost =
        {
          extraModules ? [ ],
          extraOverlays ? [ ],
        }:
        nixpkgs.lib.nixosSystem {
          system = "x86_64-linux";
          specialArgs = { inherit inputs; };
          modules = [
            home-manager.nixosModules.home-manager
            {
              nixpkgs.overlays = [
                (import ./overlays/unstable-packages.nix { inherit nixpkgs-unstable; })
              ]
              ++ extraOverlays;
            }
          ]
          ++ extraModules;
        };
    in
    {
      nixosConfigurations = {
        # nixos-anywhere --flake .#srv-1 --generate-hardware-config nixos-generate-config ./hardware-configuration.nix <hostname>
        srv-1 = mkHost {
          extraModules = [
            disko.nixosModules.disko
            agenix.nixosModules.default
            ./hosts/srv-1/configuration.nix
          ];
          extraOverlays = [
            (import ./overlays/playwright-downloader.nix { inherit downloader; })
            (import ./overlays/readlist-tagger.nix { inherit readlist-tagger; })
            (import ./overlays/reader-hub.nix { inherit reader-hub; })
          ];
        };
      };
    };
}
