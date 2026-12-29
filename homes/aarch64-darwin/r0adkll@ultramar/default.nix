{
  # Snowfall Lib provides a customized `lib` instance with access to your flake's library
  # as well as the libraries available from your flake's inputs.
  lib,
  # An instance of `pkgs` with your overlays and packages applied is also available.
  pkgs,
  # You also have access to your flake's inputs.
  inputs,

  # Additional metadata is provided by Snowfall Lib.
  namespace, # The namespace used for your flake, defaulting to "internal" if not set.
  system, # The system architecture for this host (eg. `x86_64-linux`).
  target, # The Snowfall Lib target for this system (eg. `x86_64-iso`).
  format, # A normalized name for the system target (eg. `iso`).
  virtual, # A boolean to determine whether this system is a virtual target using nixos-generators.
  systems, # An attribute map of your defined hosts.

  # All other arguments come from the system system.
  config,
  ...
}:
with lib.r0adkll;
{
  # Host-only: other homes don't use sops.
  imports = [ inputs.sops-nix.homeManagerModules.sops ];

  # Custom Configurations
  r0adkll = {
    # Enable the common CLI module configuration for this Home
    cli-apps = {
      common.enable = true;
      common.starshipConfig = ./configs/starship.toml;
    };

    environments = {
      android.enable = true;
      ios.enable = true;
    };
  };

  # Home Configuration
  home = {
    packages = with pkgs; [
      # Obsidian CLI (ships with the Obsidian.app installer >= 1.12)
      (writeShellScriptBin "obsidian" ''
        exec /Applications/Obsidian.app/Contents/MacOS/obsidian-cli "$@"
      '')
    ];
  };

  # Decrypted at login and on every switch, with the personal age key.
  sops = {
    defaultSopsFile = ./secrets/secrets.yaml;
    age.keyFile = "${config.home.homeDirectory}/Library/Application Support/sops/age/keys.txt";
    # smb://<user>@<host>/<share>
    secrets."samba/cookie-jar-url" = { };
  };

  # Keep the cookie-jar Samba share mounted while at home. Its `.local` name only
  # resolves on the home network, so elsewhere this exits quietly. `mount volume`
  # takes the password from the login keychain (saved by ticking "Remember this
  # password" in Finder).
  launchd.agents.mount-cookie-jar = {
    enable = true;
    config = {
      ProgramArguments = [
        "/bin/sh"
        "-c"
        ''
          # Missing until the sops-nix agent has run; the next interval retries.
          url=$(/bin/cat "${config.sops.secrets."samba/cookie-jar-url".path}") || exit 1
          host=''${url#*@}
          host=''${host%%/*}
          /sbin/mount | /usr/bin/grep -qF "''${url#smb:} on " && exit 0
          # Check first: `mount volume` shows an error dialog if the server is away.
          /usr/bin/nc -z -G 3 "$host" 445 >/dev/null 2>&1 || exit 0
          exec /usr/bin/osascript -e 'on run argv' -e 'mount volume (item 1 of argv)' -e 'end run' "$url"
        ''
      ];
      RunAtLoad = true;
      StartInterval = 60;
      # Rewritten on network changes, so joining the home Wi-Fi mounts promptly.
      WatchPaths = [ "/private/var/run/resolv.conf" ];
      ProcessType = "Background";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/mount-cookie-jar.log";
    };
  };
}
