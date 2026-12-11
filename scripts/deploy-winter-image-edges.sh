#!/usr/bin/env bash
set -Eeuo pipefail
umask 022
export GIT_OPTIONAL_LOCKS=0

[[ $# == 2 && $1 =~ ^[0-9a-f]{40}$ && $2 =~ ^--(check|install|rollback)$ ]]
sha=$1
mode=$2
base=91f107f2ce4b0548be1e3492e46c5ea72eb9efa7
branch=codex/myvds-winter-image-edges-20261211
repo=/docker/web-gw/repos/myvds.su
site=/docker/web-gw/www/html/myvds.su
copies=/root/myvds-release-backups
backup=$copies/winter-image-edges-${sha:0:12}
script=scripts/deploy-winter-image-edges.sh
files=(assets/style.css index.php)
old_version=20261211
new_version=20261211-edges
stage=preflight
writing=0

[[ $EUID == 0 && $(hostname -s | tr A-Z a-z) == web-gw-146 ]]
[[ $(realpath -e "$site") == "$site" && $(realpath -e "$site/assets") == "$site/assets" ]]
exec 9>/run/myvds-deploy.lock
flock -n 9
tmp=$(mktemp -d /root/.myvds-edges.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT

same() {
    [[ -f $1 && -f $2 && ! -L $1 && ! -L $2 ]] &&
        cmp -s -- "$1" "$2" &&
        [[ $(stat -c '%u:%g:%a' -- "$1") == "$(stat -c '%u:%g:%a' -- "$2")" ]]
}

publish() {
    local file=$1 source=$2 staged
    staged=$(mktemp -- "$(dirname -- "$site/$file")/.edges.XXXXXXXX") || return 1
    cp -p -- "$source" "$staged" && mv -fT -- "$staged" "$site/$file" ||
        { rm -f -- "$staged"; return 1; }
}

fetch() {
    curl --disable -fsS --connect-timeout 4 --max-time 10 --max-filesize 1500000 "https://myvds.su/$1" -o "$2"
}

check_http() {
    local version=$1 stylesheet=$2 attempt
    for attempt in 1 2 3 4; do
        if fetch "?edges=${sha:0:12}-$version-$attempt" "$tmp/page" &&
            grep -Fq 'id="datacenter"' "$tmp/page" &&
            grep -Fq "href=\"/assets/style.css?v=$version\"" "$tmp/page" &&
            fetch "assets/style.css?v=$version" "$tmp/css" &&
            cmp -s -- "$stylesheet" "$tmp/css"; then
            return 0
        fi
        sleep 1
    done
    return 1
}

restore() {
    local f
    [[ -f $backup/sha && $(cat "$backup/sha") == "$sha" ]] || return 1
    (cd "$backup" && sha256sum --status -c checksums) || return 1
    for f in "${files[@]}"; do
        same "$site/$f" "$backup/before/$f" || same "$site/$f" "$backup/after/$f" ||
            { echo "MYVDS_EDGES_CONFLICT $f"; return 1; }
    done
    for f in index.php assets/style.css; do
        if ! same "$site/$f" "$backup/before/$f"; then
            same "$site/$f" "$backup/after/$f" && publish "$f" "$backup/before/$f" || return 1
        fi
        same "$site/$f" "$backup/before/$f" || return 1
    done
    check_http "$old_version" "$backup/before/assets/style.css" || return 1
    echo MYVDS_EDGES_ROLLBACK_OK
}

on_error() {
    trap - ERR
    trap '' INT TERM HUP
    echo "MYVDS_EDGES_ERROR stage=$stage backup=$backup" >&2
    if [[ $writing == 1 ]]; then
        restore || echo "MYVDS_EDGES_ROLLBACK_INCOMPLETE compare $backup/before with $site before retrying --rollback" >&2
    fi
    exit 1
}

trap on_error ERR INT TERM HUP
if [[ $mode == --rollback ]]; then
    restore || { echo "MYVDS_EDGES_ROLLBACK_INCOMPLETE inspect $backup and paths before retrying --rollback" >&2; exit 1; }
    exit 0
fi
cd "$repo"
[[ $(pwd -P) == "$repo" && $(git rev-parse --show-toplevel) == "$repo" ]]
timeout 120 git fetch --no-tags origin "$branch"
git merge-base --is-ancestor "$sha" FETCH_HEAD
git merge-base --is-ancestor "$base" "$sha"
git show "$sha:$script" > "$tmp/run.sh"
cmp -- "$tmp/run.sh" "$0"
bash -n "$tmp/run.sh"
[[ ! -e $backup && ! -L $backup ]]
git rev-parse HEAD > "$tmp/head"
git status --porcelain -- "${files[@]}" > "$tmp/status"
echo "MYVDS_EDGES_HEAD $(cat "$tmp/head") local_target_paths=$(wc -l < "$tmp/status")"
mkdir -p "$tmp"/{before,after}/assets
for f in "${files[@]}"; do
    [[ -f $site/$f && ! -L $site/$f ]]
    git show "$base:$f" > "$tmp/original"
    cmp -- "$site/$f" "$tmp/original" || { echo "MYVDS_EDGES_CONFLICT $f"; exit 1; }
    cp -p -- "$site/$f" "$tmp/before/$f"
    git show "$sha:$f" > "$tmp/after/$f"
    chown --reference="$site/$f" "$tmp/after/$f"
    chmod --reference="$site/$f" "$tmp/after/$f"
done
if command -v php >/dev/null; then runtime=(php); else runtime=(docker exec -i ikubit_site_fpm php); fi
timeout 15 "${runtime[@]}" -l < "$tmp/after/index.php"
check_http "$old_version" "$tmp/before/assets/style.css"
echo MYVDS_EDGES_PREFLIGHT_OK
if [[ $mode == --check ]]; then exit 0; fi

stage=backup
install -d -m 700 "$copies"
mkdir -m 700 -- "$backup"
cp -a -- "$tmp"/{before,after,head,status,run.sh} "$backup/"
git diff --binary "$base" "$sha" -- "${files[@]}" > "$backup/site.patch"
echo "$sha" > "$backup/sha"
(cd "$backup" && sha256sum {before,after}/{index.php,assets/style.css} > checksums)
echo "MYVDS_EDGES_BACKUP $backup"

stage=publish
writing=1
for f in "${files[@]}"; do
    same "$site/$f" "$backup/before/$f"
    publish "$f" "$backup/after/$f"
    same "$site/$f" "$backup/after/$f"
done
stage=http
check_http "$new_version" "$backup/after/assets/style.css"
echo MYVDS_EDGES_HTTP_OK
writing=0
echo 'MYVDS_EDGES_DEPLOY_OK https://myvds.su/#top'
