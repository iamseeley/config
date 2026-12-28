{
  config,
  inputs,
  pkgs,
  ...
}:
{
  age.secrets.forgejo-runner-token.file = "${inputs.secrets}/forgejo-runner-token.age";

  # jobs labelled docker each get a throwaway container
  virtualisation.podman = {
    enable = true;
    dockerSocket.enable = true;
    defaultNetwork.settings.dns_enabled = true;
  };

  services.gitea-actions-runner = {
    package = pkgs.forgejo-runner;
    instances.thinky = {
      enable = true;
      name = "thinky";
      url = "https://forge.seeley.me";
      tokenFile = config.age.secrets.forgejo-runner-token.path;
      labels = [
        "docker:docker://node:22-bookworm"
        # runs straight on thinky and reuses its nix store; a job can do
        # anything the runner's user can, so it is only for repos only I push to
        "nix:host"
      ];
      # what a nix job finds on its PATH
      hostPackages = with pkgs; [
        bash
        coreutils
        curl
        findutils
        gawk
        gitMinimal
        gnused
        gnutar
        gzip
        just
        nix
        nodejs
        openssh
        rsync
      ];
    };
  };

  # the runner's dynamic user reaches podman's socket through its group
  systemd.services.gitea-runner-thinky.serviceConfig.SupplementaryGroups = [ "podman" ];
}
