{ pkgs, inputs, ... }:
let
  # the tailnet name lives in the private secrets repo, not here
  inherit (import "${inputs.secrets}/private.nix") tailnetHost;
in
{
  imports = [
    ../../modules/darwin/defaults.nix
    ../../modules/darwin/yabai.nix
    ../../modules/darwin/speedlog.nix
    inputs.krait.darwinModules.default
  ];

  # pages and the api stay private; only hooks go through Tailscale Funnel
  services.krait = {
    enable = true;
    hooks = "127.0.0.1:8080";
    # the public url of the hooks, for the answer links of kraits
    hooksBase = "https://${tailnetHost}";
    web = "127.0.0.1:8081";
    webHosts = [ tailnetHost ];
    api = "127.0.0.1:8082";
  };
  networking.hostName = "work-mac";
  # set when nix-darwin was first installed; never bump it
  system.stateVersion = 5;
  system.primaryUser = "tseeley";

  nix.settings.trusted-users = [ "tseeley" ];
  nixpkgs.config.allowUnfree = true;
  programs.fish.enable = true;

  environment.systemPackages = [ pkgs.ladybird ];

  users.users.tseeley = {
    home = "/Users/tseeley";
    shell = pkgs.fish;
  };
  home-manager.users.tseeley.imports = [
    ../../home/dev.nix
    ../../home/desktop.nix
  ];
  # real copies instead of symlinks, so the Dock and Spotlight keep finding Nix apps after updates
  home-manager.users.tseeley.targets.darwin = {
    linkApps.enable = false;
    copyApps.enable = true;
  };
  system.defaults.dock.persistent-apps = [
    "/Applications/Google Chrome Canary.app"
    "/Applications/Firefox.app"
    "/Users/tseeley/Applications/Home Manager Apps/Thunderbird.app"
    "/Users/tseeley/Applications/Home Manager Apps/Anki.app"
  ];
  homebrew = {
    enable = true;
    onActivation = {
      autoUpdate = true;
      # removes anything installed with brew that isn't listed here (keeps app data)
      cleanup = "uninstall";
    };
    casks = [
      "1password"
      "1password-cli"
      "alacritty"
      "alt-tab"
      "cursor"
      "docker-desktop"
      "firefox"
      "flux-app"
      "font-lilex-nerd-font"
      "google-chrome"
      "google-chrome@canary"
      "hammerspoon"
      "istat-menus"
      "kap"
      "keycastr"
      "logitune"
      "mullvad-vpn"
      "ollama-app"
      "screen-studio"
      "signal"
      "spotify"
      "syncthing-app"
      "tailscale-app"
      "zed"
      "zoom"
      "sublime-text"
      "wacom-tablet"
    ];
  };
}
