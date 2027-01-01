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
let
  hostname = "fire-nation";
  zfs_pools = [
    "ember-island" # raidz0 SSD Cache  - /mnt/cache
    "boiling-rock" # raidz2 Media Tank - /mnt/data
  ];
  # the crowdsec module's wrapper, which passes cscli its generated config
  cscli = lib.getExe (
    lib.findFirst (p: (p.name or "") == "cscli")
      (throw "the crowdsec module no longer puts its cscli wrapper in systemPackages")
      config.environment.systemPackages
  );
in
{
  imports = [
    ./hardware-configuration.nix
    ./file-systems.nix
    ./firenation
    ./services
    ./ops.nix
    ./gphotos.nix
    ./github-token.nix
    inputs.sops-nix.nixosModules.sops
  ];

  # BlueZ for Home Assistant, which drives the onboard adapter over the host's D-Bus
  hardware.bluetooth.enable = true;

  firenation.enable = true;
  firenation.edge.enable = true;
  # Only Let's Encrypt (Caddy's wildcard) may issue for the zone; Cloudflare adds CAA
  # for its own edge-certificate CAs itself, without a record here
  firenation.dns.extraRecords = [ ''CAA("@", "issue", "letsencrypt.org")'' ];
  # host services' ports; a service hostPort on one of these fails the build
  firenation.reservedPorts = [
    80 # caddy
    443 # caddy
    3002 # crowdsec API
    6061 # crowdsec metrics
  ];

  # Local Custom Configurations
  r0adkll = {

    # Setup the MOTD for this system
    motd = {
      enable = true;
      bannerText = "FireNation";
      bannerFont = "Fire Font-s.flf";
      filesystems = {
        home = "/mnt/home";
        cache = "/mnt/cache";
        media = "/mnt/data";
      };
      services = {
        Caddy = "caddy";
        Tailscale = "tailscaled";
        CrowdSec = "crowdsec";
        "Home Assistant" = "homeassistant";
      };
      userServices = {
        Plex = "plex";
        Jellyfin = "jellyfin";
        Sonarr = "sonarr";
        Radarr = "radarr";
        "Pocket ID" = "pocket-id";
        Azulon = "azulon";
      };
    };

    programs = {
      zfs-health-check = {
        enable = true;
        discordWebhookUrlFile = "/run/secrets/discord/zfs-webhook";
        discordAdminRoleId = "1256258047639158877";
        pools = zfs_pools;
      };
    };
  };

  # Bootloader Configuration
  boot = {
    loader = {
      systemd-boot.enable = true;
      efi.canTouchEfiVariables = true;
    };

    supportedFilesystems = [ "zfs" ];
    zfs = {
      forceImportRoot = false;
      extraPools = zfs_pools;
    };

    # The ARC defaults to nearly all 62 GiB of RAM, and with no swap it gives memory
    # back too slowly when the containers spike. Cap it at 32 GiB.
    kernelParams = [ "zfs.zfs_arc_max=${toString (32 * 1024 * 1024 * 1024)}" ];

    # Opening a socket autoloads its protocol's module, even unprivileged and from a
    # rootless container, and these have a history of privilege-escalation bugs. None
    # are used here; blacklisting stops the autoload but `modprobe` still works.
    # hfsplus and udf stay loadable for Mac-formatted disks and DVDs.
    blacklistedKernelModules = [
      # network protocols
      "esp4"
      "esp6"
      "rxrpc"
      "dccp"
      "sctp"
      "rds"
      "tipc"
      "n-hdlc"
      "ax25"
      "netrom"
      "x25"
      "rose"
      "decnet"
      "econet"
      "af_802154"
      "ipx"
      "appletalk"
      "psnap"
      "p8023"
      "p8022"
      "can"
      "atm"
      "phonet"
      "ieee802154"
      "6lowpan"
      # filesystems
      "cramfs"
      "freevxfs"
      "jffs2"
      "hfs"
      "squashfs"
      # hardware this box doesn't have
      "floppy"
      "vivid"
    ];
  };

  # Networking Configuration
  networking = {
    hostName = hostname;
    hostId = "787059bc";
    defaultGateway = "192.168.1.1";
    nameservers = [ "192.168.1.1" ];
    useDHCP = lib.mkDefault true;
    enableIPv6 = false;
    firewall = {
      enable = true;
      # 80/443 are opened per source by the edge (firenation/edge.nix)
      allowedTCPPorts = [ 8123 ];
    };
  };

  # Timezone & Locale
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  console = {
    font = "Lat2-Terminus16";
    keyMap = "us";
    useXkbConfig = false;
  };

  # SOPS config
  sops = {
    defaultSopsFile = ./secrets/secrets.yaml;
    defaultSopsFormat = "yaml";
    # Host key is readable by root only, so containers running as r0adkll can't reach it
    age.sshKeyPaths = [ "/etc/ssh/ssh_host_ed25519_key" ];

    secrets."crowdsec/bouncer-api-key" = { };
    secrets."samba/cookie-jar" = { };
    secrets."discord/zfs-webhook" = { };
  };

  users = {
    users = {

      # Default User
      r0adkll = {
        isNormalUser = true;
        extraGroups = [ "wheel" ]; # Enable ‘sudo’ for the user.
        initialPassword = "pass";
        linger = true;
        shell = pkgs.fish;
        openssh.authorizedKeys.keys = [
          (builtins.readFile ../../keys/dhMBP.pub)
          (builtins.readFile ../../keys/dhWIN.pub)
          (builtins.readFile ../../keys/dhRMBP.pub)
          (builtins.readFile ../../keys/ultramar.pub)
        ];
      };
    };
  };

  # System Profile Packages
  environment.systemPackages = with pkgs; [
    ghostty.terminfo # so SSH sessions from Ghostty (TERM=xterm-ghostty) work, including under sudo
    wget
    git
    git-lfs
    parted
    zfs
    cifs-utils
    eternal-terminal
    python3
    htop
    iotop
    rsync
    usbutils
  ];

  # Workarounds for the 26.05 crowdsec modules:
  # - setup runs `cscli machine add` before `capi register`, and machine add fails while
  #   the CAPI credentials file is missing; an empty one is accepted as "not registered yet"
  # - plain cscli reads /etc/crowdsec/config.yaml, which the module never writes
  #   (NixOS/nixpkgs#500515); crowdsec-bouncer-enroll below relies on it
  systemd.tmpfiles.settings."11-crowdsec-workarounds" = with config.services.crowdsec; {
    # the module creates subdirectories only; keep the root owned by the engine's user
    "/var/lib/crowdsec".d = {
      inherit user group;
      mode = "0750";
    };
    ${settings.capi.credentialsFile}.f = {
      inherit user group;
      mode = "0600";
    };
    "/etc/crowdsec/config.yaml"."L+".argument = "${(pkgs.formats.yaml { }).generate "crowdsec.yaml"
      settings.general
    }";
  };

  # The module's crowdsec-update-hub only refreshes the index, so the installed rules
  # never upgrade, then reloads crowdsec as the unprivileged crowdsec user. The module
  # also gives crowdsec no ExecReload, so that reload fails even as root
  # (NixOS/nixpkgs#473707). Instead, upgrade the installed items and restart crowdsec only
  # when they changed: a restart also restarts the firewall bouncer through
  # crowdsec-bouncer-enroll. `+` runs just the restart as root.
  systemd.services.crowdsec-update-hub.serviceConfig =
    let
      upgrade = pkgs.writeShellScript "crowdsec-hub-upgrade" ''
        set -euo pipefail
        ${cscli} --error hub update
        before=$(${cscli} hub list -o raw)
        ${cscli} --error hub upgrade
        if [ "$(${cscli} hub list -o raw)" != "$before" ]; then
          echo "hub items upgraded; restarting crowdsec"
          touch "$RUNTIME_DIRECTORY/changed"
        fi
      '';
      restart = pkgs.writeShellScript "crowdsec-restart-if-upgraded" ''
        if [ -e /run/crowdsec-update-hub/changed ]; then
          ${config.systemd.package}/bin/systemctl try-restart crowdsec.service
        fi
      '';
    in
    {
      RuntimeDirectory = "crowdsec-update-hub";
      ExecStart = lib.mkForce "${upgrade}";
      ExecStartPost = lib.mkForce "+${restart}";
    };

  # Registers each bouncer's sops key with the local API, once; stands in for
  # the module's registerBouncer (see the bouncer config above). The Caddy bouncer
  # is the edge's (firenation/edge.nix).
  systemd.services.crowdsec-bouncer-enroll = {
    description = "Register the firewall and Caddy bouncers with the local CrowdSec API";
    after = [ "crowdsec.service" ];
    requires = [ "crowdsec.service" ];
    before = [ "crowdsec-firewall-bouncer.service" ];
    requiredBy = [ "crowdsec-firewall-bouncer.service" ];
    path = [
      config.services.crowdsec.package
      pkgs.jq
    ];
    # `bouncers add` prints the key, so its stdout stays out of the journal. It only adds a
    # missing bouncer: to rotate a key, `cscli bouncers delete <name>` and restart this.
    script = ''
      enroll() {
        if ! cscli bouncers list -o json | jq -e --arg n "$1" 'any(.[]?; .name == $n)' >/dev/null; then
          cscli bouncers add "$1" --key "$(cat "$CREDENTIALS_DIRECTORY/$2")" >/dev/null
        fi
      }
      enroll crowdsec-firewall-bouncer key
      enroll caddy-bouncer caddy-key
    '';
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = config.services.crowdsec.user;
      Group = config.services.crowdsec.group;
      LoadCredential = [
        "key:${config.sops.secrets."crowdsec/bouncer-api-key".path}"
        "caddy-key:${config.sops.secrets."crowdsec/caddy-bouncer-key".path}"
      ];
    };
  };

  # Everything at home reaches the public routes through Cloudflare, so CrowdSec sees the
  # home IP as the client, and a burst of 404s from our own apps reads as
  # crowdsecurity/http-probing and bans the whole house for 4h. Keep the home IP as the
  # only entry of the `home` allowlist: LAPI drops alerts from an allowlisted IP, and
  # `allowlists add` lifts any ban already on it. The IP is dynamic, so follow it on
  # cloudflare-dyndns's schedule (firenation/dns.nix).
  systemd.services.crowdsec-allow-home = {
    description = "Keep the home IP in CrowdSec's home allowlist";
    after = [
      "crowdsec.service"
      "network-online.target"
    ];
    requires = [ "crowdsec.service" ];
    wants = [ "network-online.target" ];
    startAt = "*:0/5";
    path = [
      pkgs.curl
      pkgs.gnugrep
      pkgs.gnused
      pkgs.jq
    ];
    script = ''
      ip=$(curl -fsS4 --max-time 10 https://1.1.1.1/cdn-cgi/trace | sed -n 's/^ip=//p')
      if ! [[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]]; then
        echo "no IPv4 address in Cloudflare's trace: '$ip'" >&2
        exit 1
      fi
      ${cscli} allowlists inspect home >/dev/null 2>&1 ||
        ${cscli} allowlists create home -d "the home IP, kept current by crowdsec-allow-home"
      listed=$(${cscli} -o json allowlists inspect home | jq -r '.items[]?.value')
      for old in $listed; do
        if [ "$old" != "$ip" ]; then ${cscli} allowlists remove home "$old"; fi
      done
      if ! grep -qxF "$ip" <<<"$listed"; then
        ${cscli} allowlists add home "$ip" -d "home IP"
      fi
    '';
    serviceConfig = {
      Type = "oneshot";
      User = config.services.crowdsec.user;
      Group = config.services.crowdsec.group;
    };
  };

  # Program Configurations
  programs = {
    # Even though we enable this in r0adkll.cli-apps.common we need to enable here
    # due to a check on users.users.r0adkll.shell = pkgs.fish;
    fish.enable = true;

    # comin deploys; `nh os switch` is for debugging on the box
    nh = {
      enable = true;
      flake = "path:/home/r0adkll/.config/nixos";
      clean = {
        enable = true;
        extraArgs = "--keep-since 4d --keep 3";
      };
    };

    ssh = {
      startAgent = true;
      extraConfig = ''
        AddKeysToAgent yes
      '';
    };
  };

  # List services that you want to enable:
  services = {

    # SSH
    openssh = {
      enable = true;
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };

    # CrowdSec engine + local API. The API listens on 3002 because sabnzbd owns 8080.
    crowdsec = {
      enable = true;
      autoUpdateService = true;
      hub.collections = [
        "crowdsecurity/linux"
        "crowdsecurity/sshd"
        "crowdsecurity/http-cve"
        "crowdsecurity/whitelist-good-actors"
      ];
      localConfig.acquisitions = [
        {
          source = "journalctl";
          journalctl_filter = [ "_SYSTEMD_UNIT=sshd.service" ];
          labels.type = "syslog";
        }
      ];
      settings = {
        general.api.server = {
          enable = true;
          listen_uri = "127.0.0.1:3002";
        };
        # 6060 is the module default, and grimmory publishes 6060 on the LAN
        general.prometheus.listen_port = 6061;
        lapi.credentialsFile = "/var/lib/crowdsec/state/local_api_credentials.yaml";
        capi.credentialsFile = "/var/lib/crowdsec/state/online_api_credentials.yaml";
      };
    };

    # The module's auto-registration runs with DynamicUser, which makes systemd move
    # /var/lib/crowdsec under /var/lib/private and locks the engine out
    # (NixOS/nixpkgs#526506). crowdsec-bouncer-enroll registers this key instead.
    crowdsec-firewall-bouncer = {
      enable = true;
      registerBouncer.enable = false;
      secrets.apiKeyPath = config.sops.secrets."crowdsec/bouncer-api-key".path;
    };

    # ET
    eternal-terminal.enable = true;

    # ZFS
    zfs = {
      autoScrub = {
        enable = true;
        interval = "Sun, 02:00";
        pools = zfs_pools;
      };

      trim = {
        enable = true;
        interval = "weekly";
      };

      # Snapshots only datasets with com.sun:auto-snapshot=true; today that's just
      # boiling-rock/photos, so a deletion in Immich can be recovered from .zfs/snapshot.
      autoSnapshot = {
        enable = true;
        flags = "-k -p --utc";
        frequent = lib.mkDefault 0;
        hourly = lib.mkDefault 0;
        daily = lib.mkDefault 14;
        weekly = lib.mkDefault 8;
        monthly = lib.mkDefault 12;
      };
    };
  };

  # This option defines the first version of NixOS you have installed on this particular machine,
  # and is used to maintain compatibility with application data (e.g. databases) created on older NixOS versions.
  #
  # Most users should NEVER change this value after the initial install, for any reason,
  # even if you've upgraded your system to a new NixOS release.
  #
  # This value does NOT affect the Nixpkgs version your packages and OS are pulled from,
  # so changing it will NOT upgrade your system - see https://nixos.org/manual/nixos/stable/#sec-upgrading for how
  # to actually do that.
  #
  # This value being lower than the current NixOS release does NOT mean your system is
  # out of date, out of support, or vulnerable.
  #
  # Do NOT change this value unless you have manually inspected all the changes it would make to your configuration,
  # and migrated your data accordingly.
  #
  # For more information, see `man configuration.nix` or https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion .
  system.stateVersion = "24.05"; # Did you read the comment?
}
