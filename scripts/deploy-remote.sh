#!/usr/bin/env bash
# Run over SSH. Never sources wp-config.php or changes WordPress/database settings.
set -euo pipefail
umask 077
[[ $# == 8 ]] || { echo 'Invalid deployment arguments' >&2; exit 2; }
wp_root=$1 state_dir=$2 kind=$3 slug=$4 entrypoint=$5 revision=$6 incoming=$7 health_url=$8
case "$kind/$slug/$entrypoint" in
  themes/tehranwallet-theme/functions.php|plugins/tehranwallet-core/tehranwallet-core.php|plugins/soran-login-panel/kadec-mobile-login.php|plugins/soraun-warranty/soraun-warranty.php) ;;
  *) echo 'Component not allowlisted' >&2; exit 2 ;;
esac
[[ "$revision" =~ ^[0-9a-f]{40}$ ]] || exit 2
[[ "$health_url" == https://* ]] || { echo 'HTTPS health URL required' >&2; exit 2; }
for executable in rsync php tar curl flock realpath; do command -v "$executable" >/dev/null; done
wp_root=$(realpath -e -- "$wp_root")
state_dir=$(realpath -e -- "$state_dir")
incoming=$(realpath -e -- "$incoming")
[[ -f "$wp_root/wp-config.php" && -f "$wp_root/wp-load.php" ]] || { echo 'Invalid WordPress root' >&2; exit 2; }
case "$state_dir/" in "$wp_root/"*) echo 'Deployment state must be outside WordPress' >&2; exit 2 ;; esac
case "$incoming/" in "$state_dir/incoming/"*) ;; *) echo 'Invalid staging directory' >&2; exit 2 ;; esac
parent=$(realpath -e -- "$wp_root/wp-content/$kind")
target="$parent/$slug"
[[ ! -L "$target" && -d "$target" && -f "$target/$entrypoint" && -w "$target" ]] || { echo 'Existing writable component directory required; symlinks are not supported' >&2; exit 2; }
# Serializes deployments across ALL component repositories on this site.
exec 9>"$state_dir/site.lock"
flock -w 300 9
package="$incoming/package.tgz"
[[ -s "$package" ]] || exit 2
while IFS= read -r path; do
  case "$path" in /*|../*|*/../*|*/..) echo 'Unsafe archive path' >&2; exit 2 ;; esac
done < <(tar -tzf "$package")
release="$incoming/release"
mkdir "$release"
tar -xzf "$package" --no-same-owner -C "$release"
[[ -f "$release/$entrypoint" ]] || exit 2
while IFS= read -r -d '' file; do php -l "$file" >/dev/null; done < <(find "$release" -type f -name '*.php' -print0)
# A complete backup allows removed files to be restored too.
mkdir -p "$state_dir/backups/$slug"
backup=$(mktemp -d "$state_dir/backups/$slug/${revision}.XXXXXX")
rsync -a -- "$target/" "$backup/"
rollback_needed=1
rollback() {
  status=$?
  trap - EXIT
  if [[ ${rollback_needed:-0} == 1 ]]; then
    echo 'Deployment failed; restoring component backup' >&2
    if ! rsync -rlpt --delete -- "$backup/" "$target/"; then
      echo "ROLLBACK FAILED. Backup retained at: $backup" >&2
      exit 1
    fi
  fi
  exit "$status"
}
trap rollback EXIT
# --delete is scoped to the allowlisted component, never wp-content or WP root.
find "$release" -type d -exec chmod 755 {} +
find "$release" -type f -exec chmod 644 {} +
rsync -rlpt --delete --delay-updates --exclude=.git/ --exclude=.env --exclude=.env.* -- "$release/" "$target/"
separator='?'; [[ "$health_url" != *\?* ]] || separator='&'
curl --fail --silent --show-error --location --retry 2 --max-time 30 --output /dev/null "${health_url}${separator}tw_deploy_check=${revision}"
printf '%s\n' "$revision" > "$state_dir/$slug.last-success"
rollback_needed=0
trap - EXIT
rm -rf -- "$incoming"
printf 'Deployed %s at %s. Previous files retained in %s\n' "$slug" "$revision" "$backup"
