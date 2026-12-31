#!/usr/bin/env bash
#
# Printdesk on fire-nation: the two secrets it reads from the environment.
# Run from the dotfiles root on the Mac:
#   bash systems/x86_64-linux/fire-nation/scripts/printdesk-setup.sh [secret-key]
#
# PRINTDESK_SECRET_KEY encrypts the printer access codes in Printdesk's database. It is
# generated once into the sops file as printdesk/secret-key and never replaced: a new key makes
# the stored access codes unreadable. With the argument secret-key the script stops there.
#
# PRINTDESK_OIDC_CLIENT_SECRET is the secret of Printdesk's client in Pocket ID. Create the
# client first (https://firenation.app, Settings > OIDC Clients):
#   Client ID      printdesk (if Pocket ID won't take a custom id, put the one it generates in
#                  PRINTDESK_OIDC_CLIENT_ID in services/printdesk.nix)
#   Callback URL   https://printdesk.firenation.app/auth/callback
#   Scopes         openid profile email
# Pocket ID shows the secret once. This script then asks for it without echoing it and stores it in
# the sops file as printdesk/oidc-client-secret, which services/printdesk.nix reads. Running it
# again replaces the value, for when the secret is regenerated in Pocket ID.

set -euo pipefail

# sops runs this script as $EDITOR on the decrypted file; the key and value come from the
# environment, so the value never reaches argv.
if [[ -n "${PRINTDESK_SOPS_VALUE:-}" ]]; then
  python3 -I - "$1" <<'EOF'
import json, os, sys
path = sys.argv[1]
key = os.environ["PRINTDESK_SOPS_KEY"]
line = "%s: %s\n" % (key, json.dumps(os.environ["PRINTDESK_SOPS_VALUE"]))
lines = open(path).readlines()
if "printdesk:\n" in lines:
    start = lines.index("printdesk:\n") + 1
    end = start
    while end < len(lines) and lines[end].startswith(" "):
        end += 1
    block = lines[start:end]
    # sops chooses the indent when it writes the file out; match it, or the YAML breaks
    indent = block[0][: len(block[0]) - len(block[0].lstrip())] if block else "    "
    # the last line of defence for secret-key: a failed editor leaves the file alone
    if key == "secret-key" and any(l.lstrip().startswith(key + ":") for l in block):
        sys.exit("printdesk/secret-key exists; not replacing it.")
    lines[start:end] = [indent + line] + [l for l in block if not l.startswith(indent + key + ":")]
else:
    if lines and not lines[-1].endswith("\n"):
        lines[-1] += "\n"
    lines += ["printdesk:\n", "    " + line]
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

# put KEY VALUE — write printdesk/KEY.
put() {
  PRINTDESK_SOPS_KEY="$1" PRINTDESK_SOPS_VALUE="$2" \
    EDITOR="bash $(realpath "$0")" sops edit "$SECRETS"
  echo "printdesk/$1 written to $SECRETS."
}

# sops leaves key names unencrypted, but only a successful decrypt proves one is absent.
sops --decrypt "$SECRETS" >/dev/null
if sops --decrypt --extract '["printdesk"]["secret-key"]' "$SECRETS" >/dev/null 2>&1; then
  echo "printdesk/secret-key exists; keeping it."
else
  put secret-key "$(openssl rand -base64 32)"
fi
[[ "${1:-}" != secret-key ]] || exit 0

read -rsp "Printdesk's client secret from Pocket ID: " secret
echo
[[ -n "$secret" ]] || {
  echo "Nothing entered; nothing written." >&2
  exit 1
}

put oidc-client-secret "$secret"
