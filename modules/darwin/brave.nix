{ lib, pkgs, ... }:
let
  # Brave's policies, as on brave://policy. Brave installs from the Homebrew
  # cask so it keeps updating itself; these decide how it behaves. Brave
  # Sync, not this, carries bookmarks and settings to the phone.
  policies = {
    ExtensionInstallForcelist = [
      # Bitwarden, the password manager
      "nngceckbapebfimnlniiiahkandclblb;https://clients2.google.com/service/update2/crx"
      # Kagi's own, which keeps Kagi signed in for private windows
      "cdglnehniifkbagbbombnjghhcihifij;https://clients2.google.com/service/update2/crx"
    ];
    # Bitwarden is the password manager
    PasswordManagerEnabled = false;
    AutofillCreditCardEnabled = false;
    AutofillAddressEnabled = false;

    # Kagi is the search engine
    DefaultSearchProviderEnabled = true;
    DefaultSearchProviderName = "Kagi";
    DefaultSearchProviderKeyword = "kagi.com";
    DefaultSearchProviderSearchURL = "https://kagi.com/search?q={searchTerms}";
    DefaultSearchProviderSuggestURL = "https://kagi.com/api/autosuggest?q={searchTerms}";

    # none of Brave's extras
    BraveRewardsDisabled = true;
    BraveWalletDisabled = true;
    BraveVPNDisabled = true;
    BraveAIChatEnabled = false;
    BraveNewsDisabled = true;
    BraveTalkDisabled = true;
    BravePlaylistEnabled = false;
    BraveSpeedreaderEnabled = false;
    BraveWebDiscoveryEnabled = false;
    TorDisabled = true;

    # no usage reports
    BraveP3AEnabled = false;
    BraveStatsPingEnabled = false;
    MetricsReportingEnabled = false;
  };

  plist = pkgs.writeText "com.brave.Browser.plist" (
    lib.generators.toPlist { escape = true; } policies
  );
  dir = "/Library/Managed Preferences";

  # Without device management, a file here is the way to give Brave mandatory
  # policies. macOS may clear the folder, so this runs at every switch and boot.
  install = pkgs.writeShellScript "brave-policies" ''
    mkdir -p "${dir}"
    install -m 0644 -o root -g wheel ${plist} "${dir}/com.brave.Browser.plist"
  '';
in
{
  homebrew.casks = [ "brave-browser" ];

  system.activationScripts.postActivation.text = lib.mkAfter ''
    echo "installing Brave's policies..." >&2
    ${install}
  '';

  launchd.daemons.brave-policies.serviceConfig = {
    ProgramArguments = [ "${install}" ];
    RunAtLoad = true;
  };
}
