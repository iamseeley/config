{ pkgs, ... }:
let
  tseeleyKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIN6eIhu9iBunU+qDWOhzlRl7ysd630O29jR6Zk0125da tseeley@ts.local";
in
{
  imports = [ ./notify-failure.nix ];

  nix.settings.trusted-users = [ "@wheel" ];

  nix.gc.dates = "weekly";

  time.timeZone = "America/Chicago";
  i18n.defaultLocale = "en_US.UTF-8";

  users.users.tseeley = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    openssh.authorizedKeys.keys = [ tseeleyKey ];
  };
  users.users.root.openssh.authorizedKeys.keys = [ tseeleyKey ];

  services.openssh = {
    enable = true;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
  };

  # agenix decrypts with a post-quantum age key, not the ssh host key
  age.identityPaths = [ "/etc/age/host.key" ];

  networking.firewall.enable = true;
  networking.firewall.trustedInterfaces = [ "tailscale0" ];

  services.tailscale.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    git
    curl
    htop
  ];
}
