{ config, inputs, ... }:
{
  imports = [
    ./backup.nix
    inputs.family-site.nixosModules.notes
  ];

  # the service's code and module live in the site repo, next to the
  # client-side notes.js that calls it
  services.family-notes = {
    enable = true;
    adminTokenFile = config.age.secrets.family-notes-admin.path;
  };

  age.secrets.family-notes-admin.file = "${inputs.secrets}/family-notes-admin.age";

  # One shared password for the whole family. The hash is a bcrypt digest
  # produced by `caddy hash-password`; agenix keeps it out of the repo.
  age.secrets.family-site-basicauth = {
    file = "${inputs.secrets}/family-site-basicauth.age";
    owner = config.services.caddy.user;
    group = config.services.caddy.group;
  };

  # what relatives have written; it exists nowhere else
  services.backup.sqliteDatabases = [ "${config.services.family-notes.stateDir}/notes.db" ];
}
