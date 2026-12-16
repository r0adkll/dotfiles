# Home Assistant, the Discord bot, and identity (Pocket ID + tinyauth).
{ ... }:
{
  # Home Assistant is host-networked and rootful, so it isn't a routed service: this is its
  # private route (tailnet/LAN only). HA has its own login, and tinyauth would break the
  # companion app. HA accepts the proxied requests only with, in its configuration.yaml:
  #   http: { use_x_forwarded_for: true, trusted_proxies: [127.0.0.1] }
  firenation.routes.homeassistant = {
    subdomain = "home";
    port = 8123;
  };

  firenation.services = {
    # Host networking for device discovery; LAN clients also reach it directly on :8123
    # (firewall open in default.nix).
    homeassistant = {
      image = "ghcr.io/home-assistant/home-assistant:stable";
      identity = "image";
      uid = 0;
      network = null;
      # Bluetooth (BlueZ over D-Bus) and DHCP discovery (raw sockets) need real root
      rootful = true;
      volumes = [
        "/etc/localtime:/etc/localtime:ro"
        "/run/dbus:/run/dbus:ro"
      ];
      extraConfig.containerConfig = {
        networks = [ "host" ];
        podmanArgs = [ "--privileged" ];
      };
    };

    pocket-id = {
      image = "ghcr.io/pocket-id/pocket-id:v2";
      # --user: the entrypoint execs straight away instead of chowning and su-exec'ing as
      # root, so the container needs no capabilities (below)
      identity = "user";
      uid = 1018;
      port = 1411;
      hostPort = 1411;
      access = "public";
      subdomain = "@";
      state."" = "/app/data";
      environment = {
        APP_URL = "https://firenation.app";
        TRUST_PROXY = "true";
      };
      secrets.env = {
        ENCRYPTION_KEY = "pocket-id/encryption-key";
        MAXMIND_LICENSE_KEY = "pocket-id/maxmind-license-key";
      };
      extraConfig.containerConfig = {
        healthCmd = "/app/pocket-id healthcheck";
        healthInterval = "90s";
        # It writes only /app/data; /tmp and /var/tmp become tmpfs
        readOnly = true;
        noNewPrivileges = true;
        dropCapabilities = [ "all" ];
      };
    };

    tinyauth = {
      image = "ghcr.io/tinyauthapp/tinyauth:v5";
      identity = "image";
      uid = 0;
      port = 3003;
      hostPort = 3003;
      access = "private";
      subdomain = "tinyauth";
      state = { };
      environment = {
        TINYAUTH_SERVER_PORT = "3003";
        TINYAUTH_DATABASE_PATH = "/data/tinyauth.db";
        TINYAUTH_APPURL = "https://tinyauth.firenation.app";
        TINYAUTH_OAUTH_WHITELIST = "veedubusc@gmail.com";
        TINYAUTH_OAUTH_AUTOREDIRECT = "pocketid";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_CLIENTID = "73510c5f-a757-42d9-b0bc-294e51538e6c";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_AUTHURL = "https://firenation.app/authorize";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_TOKENURL = "https://firenation.app/api/oidc/token";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_USERINFOURL = "https://firenation.app/api/oidc/userinfo";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_REDIRECTURL = "https://tinyauth.firenation.app/api/oauth/callback/pocketid";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_SCOPES = "openid email profile groups";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_NAME = "Pocket ID";
      };
      secrets.env = {
        TINYAUTH_AUTH_USERS = "tinyauth/users";
        TINYAUTH_OAUTH_PROVIDERS_POCKETID_CLIENTSECRET = "tinyauth/pocketid-client-secret";
      };
    };
  };

  # Azulon v2 (native unit; see firenation/azulon.nix). Ids are the production Discord
  # channels and roles; the dev channels live only in the Mac's settings.local.json.
  firenation.azulon = {
    enable = true;
    discord = {
      guildId = "1254543229295005777";
      clientId = "1256307018940285081";
      channels = {
        gate = "1256256920444997662"; # #great-gates-of-azulon
        welcome = "1254543229781672109"; # #welcome
        admin = "1256624897807876118"; # #citizenship-applications
        requests = "1254999295271239772"; # #requests
      };
      roles = {
        citizen = "1256259142935515136"; # Fire Nation Citizen
        admin = "1256258047639158877"; # Firelord
      };
    };
    serverEmoji = "<:firenation:1256609498638848040>";
    pocketIdInternalUrl = "http://127.0.0.1:1411";
    # Citizen passport page at passport.firenation.app (Azulon design Q64–Q68): its own
    # Access application and Pocket ID client, both from Azulon's scripts/passport-wizard.sh.
    passport = {
      enable = true;
      accessAud = "2704852ad8826261c922df53e37cf3a5e777fcfd47e34b0df751ea47f953d769";
      oidcClientId = "df908484-6ef0-4646-8fa2-feef1ad66142";
    };
    cloudflare = {
      accountId = "e3385a3a5652e8459c1cc28ecd5d2466";
      accessAppIds = [
        "0cd38ffa-c9b4-42d9-a268-655b4cfdb805" # audiobookshelf (abs.)
      ];
      # Reusable Service Auth policy "Azulon app tokens"; Azulon owns its include list.
      appTokenPolicyId = "4c7b71ae-1f04-495f-b972-7ba9fa3a2b23";
    };
  };
}
