{
  description = "tseeley's system configuration";

  inputs = {
    # the Mac tracks unstable; servers track the current NixOS release
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:nixos/nixpkgs/nixos-26.05";
    # only for Syncthing 2.2.0 (CVE-2026-147690), on thinky and the Mac, until
    # nixos-26.05 gets the fix and the Mac's unstable moves past it
    nixpkgs-syncthing.url = "github:nixos/nixpkgs/nixos-unstable";

    # the master branch goes with nixpkgs unstable; a release branch only with its own release
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    home-manager-stable = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs-stable";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    agenix = {
      url = "github:ryantm/agenix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # private repo of agenix secrets, encrypted to post-quantum age keys. Pushed
    # to forge.seeley.me, but read from its GitHub mirror: the forge runs on
    # apps, and rebuilding a broken apps can't depend on apps.
    secrets = {
      url = "git+ssh://git@github.com/iamseeley/secrets";
      flake = false;
    };

    # family.seeley.me's notes service (nixosModules.notes); private, and read
    # from its GitHub mirror for the same reason as secrets
    family-site = {
      url = "git+ssh://git@github.com/iamseeley/family.seeley.me?shallow=1";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # not following nixpkgs: krait pins the release with the rust version it needs
    krait.url = "git+file:///Users/tseeley/Workspace/krait/krait";
  };

  outputs =
    {
      self,
      nixpkgs,
      nixpkgs-stable,
      nix-darwin,
      home-manager,
      home-manager-stable,
      disko,
      agenix,
      ...
    }@inputs:
    let
      # every machine runs home-manager for tseeley with at least the cli setup
      homeManager = {
        home-manager.useGlobalPkgs = true;
        home-manager.useUserPackages = true;
        home-manager.backupFileExtension = "bak";
        home-manager.users.tseeley = import ./home/cli.nix;
        home-manager.extraSpecialArgs = { inherit inputs; };
      };

      mkDarwinSystem =
        hostname:
        nix-darwin.lib.darwinSystem {
          system = "aarch64-darwin";
          specialArgs = { inherit inputs; };
          modules = [
            ./machines/${hostname}
            ./modules/common/nix.nix
            home-manager.darwinModules.home-manager
            agenix.darwinModules.default
            homeManager
          ];
        };

      mkNixosSystem =
        hostname: system:
        nixpkgs-stable.lib.nixosSystem {
          inherit system;
          specialArgs = { inherit inputs; };
          modules = [
            ./machines/${hostname}
            ./modules/common/nix.nix
            home-manager-stable.nixosModules.home-manager
            agenix.nixosModules.default
            disko.nixosModules.disko
            homeManager
          ];
        };
      forAllSystems = nixpkgs.lib.genAttrs [
        "aarch64-darwin"
        "x86_64-linux"
      ];
    in
    {
      darwinConfigurations = {
        "work-mac" = mkDarwinSystem "work-mac";
      };

      nixosConfigurations = {
        "apps" = mkNixosSystem "apps" "x86_64-linux";
        "thinky" = mkNixosSystem "thinky" "x86_64-linux";
      };

      formatter = forAllSystems (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);

      # `nix flake check` builds every machine for the current platform
      checks = {
        x86_64-linux = nixpkgs.lib.mapAttrs (
          _: machine: machine.config.system.build.toplevel
        ) self.nixosConfigurations;
        aarch64-darwin = nixpkgs.lib.mapAttrs (_: machine: machine.system) self.darwinConfigurations;
      };
    };
}
