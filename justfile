default:
    @just --list

# Deploy a NixOS host: just deploy apps [switch|dry-activate|boot]
deploy host action="switch":
    nix run nixpkgs#nixos-rebuild -- {{action}} --flake .#{{host}} --target-host {{host}} --build-host {{host}}

# Roll a host back to its previous generation
rollback host:
    nix run nixpkgs#nixos-rebuild -- switch --rollback --target-host {{host}}

# Check whether the repo matches what's running on a host
drift host:
    @test "$(nix eval --raw .#nixosConfigurations.{{host}}.config.system.build.toplevel.outPath)" = "$(ssh {{host}} readlink /run/current-system)" && echo "in sync" || echo "differs"

# Update all flake inputs
update:
    nix flake update

# Re-encrypt secrets after changing keys in secrets.nix
rekey:
    cd ~/config-secrets && agenix -r -i ~/.config/age/tseeley.key

# Show what dns-push would change at Porkbun
dns-preview:
    @just _dnscontrol preview

# Make the records at Porkbun match dns/dnsconfig.js in the private secrets repo
dns-push:
    @just _dnscontrol push

# Runs dnscontrol with the Porkbun keys decrypted into its environment only
_dnscontrol command:
    #!/usr/bin/env bash
    set -euo pipefail
    set -a
    source <(cd ~/config-secrets && agenix -d porkbun.age -i ~/.config/age/tseeley.key)
    set +a
    cd ~/config-secrets/dns && nix run nixpkgs#dnscontrol -- {{command}} --creds creds.json

# Publish the latest tseeley.com commit
site:
    nix flake update tseeley-site
    just deploy apps

# Build family.seeley.me and rsync it to the server. Content only: no
# nixos-rebuild, because the site is not part of the machine's closure.
family:
    #!/usr/bin/env bash
    set -euo pipefail
    cd ~/Workspace/family.seeley.me
    nix run nixpkgs#zola -- build
    rsync -az --delete public/ apps:/var/www/family/
    echo "published to origin.family.seeley.me"

# Rebuild and activate this Mac
switch:
    sudo darwin-rebuild switch --flake .#work-mac
