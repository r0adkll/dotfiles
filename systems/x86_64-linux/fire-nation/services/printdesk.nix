# Printdesk (github.com/r0adkll/printdesk): print project manager. One container, a Kotlin
# server that also serves its web app. Deployment notes: docs/DEPLOY.md in that repo.
{ ... }:
{
  firenation.services.printdesk = {
    azulon = {
      # Not offered to citizens: only the owner is on PRINTDESK_OIDC_ALLOWED below.
      enable = false;
      description = "Print projects";
      strategy = "sso";
      # Cloudflare Access is off for now (decided 2026-12-30). The desktop app and the CLI send
      # only a Printdesk bearer token, which Access would turn away before it reached the server,
      # and every API route already needs a session or a token. Moot while the route is private;
      # it matters once access = "public". Turning it on means an Access application in
      # Cloudflare, its id in firenation.azulon.cloudflare.accessAppIds (services/apps.nix), and
      # either appToken = true with the apps sending an Access service token, or apps that only
      # work on the LAN/tailnet.
      behindAccess = false;
      healthPath = "/healthz";
      order = 7;
    };
    # No release is tagged yet; pin a version (as Armarium does) once one is.
    image = "ghcr.io/r0adkll/printdesk:main";
    identity = "user";
    uid = 1026;
    port = 8080;
    hostPort = 8091;
    # Tailnet/LAN only until the owner decides otherwise; "public" also needs a DNS push.
    access = "private";
    subdomain = "printdesk";
    # db/, files/, backup/ and session.key. The server snapshots its database to
    # backup/printdesk.db at 02:30 (in TZ, which every quadlet gets from time.timeZone), ahead of
    # restic at 03:00 and 03:30 (ops.nix). Restore from that file, never from db/printdesk.db:
    # stop the container, copy backup/printdesk.db over db/printdesk.db, delete
    # db/printdesk.db-wal and -shm, start it.
    state."" = "/data";
    environment = {
      # the container user has no passwd entry; the JVM wants a writable home
      HOME = "/data";
      PRINTDESK_PUBLIC_URL = "https://printdesk.firenation.app";
      # Pocket ID client, registered by hand in its UI: redirect
      # https://printdesk.firenation.app/auth/callback, scopes openid profile email
      PRINTDESK_OIDC_ISSUER = "https://firenation.app";
      PRINTDESK_OIDC_CLIENT_ID = "printdesk";
      # the server refuses to start with an issuer and no allow-list
      PRINTDESK_OIDC_ALLOWED = "veedubusc@gmail.com";
    };
    # values come from scripts/printdesk-setup.sh, which writes them with sops
    secrets.env.PRINTDESK_OIDC_CLIENT_SECRET = "printdesk/oidc-client-secret";
    # encrypts printer access codes in the database: never replace it
    secrets.env.PRINTDESK_SECRET_KEY = "printdesk/secret-key";
    # The server runs slicers (~1 GB each) beside the JVM, and the host has no swap: a runaway
    # slice must not starve the box. A container limit, so the JVM sizes its heap from it.
    extraConfig.containerConfig.memory = "4g";
  };
}
