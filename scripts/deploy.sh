#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
for name in DEPLOY_HOST DEPLOY_USER DEPLOY_SSH_KEY DEPLOY_KNOWN_HOSTS WP_ROOT DEPLOY_STATE_DIR HEALTH_URL GITHUB_SHA RUNNER_TEMP; do
  [[ -n "${!name:-}" ]] || { echo "Missing configuration: $name" >&2; exit 2; }
done
port=${DEPLOY_PORT:-22}
[[ "$port" =~ ^[0-9]+$ && "$port" -gt 0 && "$port" -lt 65536 ]] || exit 2
[[ "$DEPLOY_USER" =~ ^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$ && "$DEPLOY_HOST" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]] || exit 2
[[ "$WP_ROOT" == /* && "$DEPLOY_STATE_DIR" == /* ]] || exit 2
slug=$(python3 -c 'import json;print(json.load(open("deployment/component.json"))["slug"])')
kind=$(python3 -c 'import json;print(json.load(open("deployment/component.json"))["kind"])')
entrypoint=$(python3 -c 'import json;print(json.load(open("deployment/component.json"))["entrypoint"])')
ssh_dir=$(mktemp -d "$RUNNER_TEMP/tw-deploy-ssh.XXXXXX")
trap 'rm -rf -- "$ssh_dir"' EXIT
chmod 700 "$ssh_dir"
printf '%s\n' "$DEPLOY_SSH_KEY" > "$ssh_dir/key"
printf '%s\n' "$DEPLOY_KNOWN_HOSTS" > "$ssh_dir/known_hosts"
chmod 600 "$ssh_dir/key" "$ssh_dir/known_hosts"
ssh_options=(-i "$ssh_dir/key" -p "$port" -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o "UserKnownHostsFile=$ssh_dir/known_hosts" -o ConnectTimeout=20 -o ServerAliveInterval=20)
remote="$DEPLOY_USER@$DEPLOY_HOST"
printf -v quoted_state '%q' "$DEPLOY_STATE_DIR"
incoming=$(ssh "${ssh_options[@]}" "$remote" "umask 077; mkdir -p $quoted_state/incoming && mktemp -d $quoted_state/incoming/release.XXXXXXXX")
[[ "$incoming" == "$DEPLOY_STATE_DIR/incoming/"* && "$incoming" != *$'\n'* ]] || exit 2
printf -v quoted_incoming '%q' "$incoming/package.tgz"
ssh "${ssh_options[@]}" "$remote" "cat > $quoted_incoming" < .deploy-build/package.tgz
printf -v remote_command 'bash -s -- %q %q %q %q %q %q %q %q' "$WP_ROOT" "$DEPLOY_STATE_DIR" "$kind" "$slug" "$entrypoint" "$GITHUB_SHA" "$incoming" "$HEALTH_URL"
ssh "${ssh_options[@]}" "$remote" "$remote_command" < scripts/deploy-remote.sh
