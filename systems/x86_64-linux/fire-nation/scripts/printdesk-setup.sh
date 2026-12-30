#!/usr/bin/env bash
#
# Printdesk on fire-nation: the one secret it reads from the environment.
# Run from the dotfiles root on the Mac:
#   bash systems/x86_64-linux/fire-nation/scripts/printdesk-setup.sh
#
# PRINTDESK_OIDC_CLIENT_SECRET is the secret of Printdesk's client in Pocket ID. Create the
# client first (https://firenation.app, Settings > OIDC Clients):
#   Client ID      printdesk (if Pocket ID won't take a custom id, put the one it generates in
#                  PRINTDESK_OIDC_CLIENT_ID in services/printdesk.nix)
#   Callback URL   https://printdesk.firenation.app/auth/callback
#   Scopes         openid profile email
# Pocket ID shows the secret once. This script asks for it without echoing it and stores it in
# the sops file as printdesk/oidc-client-secret, which services/printdesk.nix reads. Running it
# again replaces the value, for when the secret is regenerated in Pocket ID.

set -euo pipefail

# sops runs this script as $EDITOR on the decrypted file; the value comes from the
# environment, so it never reaches argv.
if [[ -n "${PRINTDESK_SOPS_VALUE:-}" ]]; then
  python3 -I - "$1" <<'EOF'
import json, os, sys
path = sys.argv[1]
line = "  oidc-client-secret: %s\n" % json.dumps(os.environ["PRINTDESK_SOPS_VALUE"])
lines = open(path).readlines()
if "printdesk:\n" in lines:
    start = lines.index("printdesk:\n") + 1
    end = start
    while end < len(lines) and lines[end].startswith(" "):
        end += 1
    block = [l for l in lines[start:end] if not l.startswith("  oidc-client-secret:")]
    lines[start:end] = [line] + block
else:
    if lines and not lines[-1].endswith("\n"):
        lines[-1] += "\n"
    lines += ["printdesk:\n", line]
open(path, "w").writelines(lines)
EOF
  exit 0
fi

SECRETS="systems/x86_64-linux/fire-nation/secrets/secrets.yaml"
[[ -f "$SECRETS" ]] || {
  echo "Run this from the dotfiles root ($SECRETS not found)." >&2
  exit 1
}
command -v sops >/dev/null || {
  echo "sops is required." >&2
  exit 1
}

read -rsp "Printdesk's client secret from Pocket ID: " secret
echo
[[ -n "$secret" ]] || {
  echo "Nothing entered; nothing written." >&2
  exit 1
}

PRINTDESK_SOPS_VALUE="$secret" EDITOR="bash $(realpath "$0")" sops edit "$SECRETS"
echo "printdesk/oidc-client-secret written to $SECRETS."
