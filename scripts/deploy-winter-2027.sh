#!/bin/bash
set -Eeuo pipefail
umask 022
export GIT_OPTIONAL_LOCKS=0
sha=${1:-}; mode=${2:-}; id=${3:-winter-2027-r1}
base=875f26414d95a2069d17622ad7d711d66d4d5abb
branch=codex/winter-2027-20261211
site=/docker/web-gw/www/html/myvds.su
b=/root/myvds-release-backups/$id
[[ $EUID == 0 && $sha =~ ^[0-9a-f]{40}$ && $id =~ ^winter-2027-[a-zA-Z0-9-]+$ ]]
[[ $mode =~ ^--(check|install|rollback)$ && $(realpath -e "$site") == "$site" ]]
exec 9>/run/myvds-deploy.lock
flock -n 9
t=$(mktemp -d /root/.winter-web.XXXXXXXX)
trap 'rm -rf -- "$t"' EXIT
files=(assets/winter-2027.webp assets/style.css assets/app.js index.php)
fetch(){ timeout 24 curl -fsS --connect-timeout 5 --max-time 10 --retry 1 "https://myvds.su/$1" -o "$2"; }
equal(){
    if [[ -f $1 && -f $2 && ! -L $1 && ! -L $2 ]]; then
        cmp -s "$1" "$2" && [[ $(stat -c '%u:%g:%a' "$1") == "$(stat -c '%u:%g:%a' "$2")" ]]
    else [[ ! -e $1 && ! -e $2 && ! -L $1 && ! -L $2 ]]; fi
}
put(){
    local f=$1 src=$2 tmp
    if [[ ! -e $src ]]; then rm -f -- "$site/$f" || return 1; return 0; fi
    tmp=$(mktemp "$(dirname "$site/$f")/.winter.XXXXXXXX") || return 1
    cp -p "$src" "$tmp" && mv -fT "$tmp" "$site/$f" || { rm -f "$tmp"; return 1; }
}
restore(){
    local f i
    [[ -f $b/sha && $(cat "$b/sha") == "$sha" ]] || return 1
    for f in "${files[@]}"; do
        equal "$site/$f" "$b/before/$f" || equal "$site/$f" "$b/after/$f" || { echo "CONFLICT $f"; return 1; }
    done
    for ((i=${#files[@]}-1;i>=0;i--)); do
        f=${files[i]}; put "$f" "$b/before/$f" && equal "$site/$f" "$b/before/$f" || return 1
    done
    fetch "?restore=$id" "$t/restored" && grep -q 'id="plans"' "$t/restored" &&
        ! grep -q 'class="winter-offer"' "$t/restored" && echo WINTER_WEB_ROLLBACK_OK
}
if [[ $mode == --rollback ]]; then restore || { echo ROLLBACK_INCOMPLETE; exit 1; }; exit; fi
mutate=0; stage=preflight
fail(){
    trap - ERR INT TERM
    echo "WINTER_WEB_ERROR stage=$stage backup=$b" >&2
    if [[ $mutate == 1 ]]; then restore || echo ROLLBACK_INCOMPLETE >&2; fi
    exit 1
}
trap fail ERR INT TERM
[[ ! -e $b && $(git rev-parse --show-toplevel) == "$(pwd -P)" ]]
timeout 120 git fetch --no-tags origin "$branch"
git merge-base --is-ancestor "$sha" FETCH_HEAD
git merge-base --is-ancestor "$base" "$sha"
git show "$sha:scripts/deploy-winter-2027.sh" > "$t/run.sh"
cmp "$t/run.sh" "$0"
bash -n "$t/run.sh"
git rev-parse HEAD | tee "$t/head"
git status --short -- "${files[@]}" | tee "$t/status"
git diff --binary "$base" "$sha" -- "${files[@]}" > "$t/site.patch"
mkdir -p "$t"/{before,after}/assets
for f in "${files[@]}"; do
    [[ $(realpath -m "$site/$f") == "$site/$f" && ! -L $site/$f ]]
    git show "$sha:$f" > "$t/after/$f"
    if [[ $f == assets/winter-2027.webp ]]; then
        [[ ! -e $site/$f ]]
        chmod 644 "$t/after/$f"
        chown --reference="$site/assets/style.css" "$t/after/$f"
    else
        git show "$base:$f" > "$t/original"
        cmp "$site/$f" "$t/original" || { echo "CONFLICT $f"; exit 1; }
        cp -p "$site/$f" "$t/before/$f"
        chown --reference="$site/$f" "$t/after/$f"
        chmod --reference="$site/$f" "$t/after/$f"
    fi
done
if command -v php >/dev/null; then runtime=(php)
else
    container=${MYVDS_PHP_CONTAINER:-$(docker ps --format '{{.Names}} {{.Image}}' | awk 'tolower($0) ~ /php/ {print $1;exit}')}
    [[ -n $container ]]
    runtime=(docker exec -i "$container" php)
fi
timeout 15 "${runtime[@]}" -l < "$t/after/index.php"
timeout 15 "${runtime[@]}" < "$t/after/index.php" > "$t/page"
[[ $(grep -c 'class="plan-card winter-plan"' "$t/page") == 9 ]]
fetch "?check=$id" "$t/current"
grep -q 'id="plans"' "$t/current"
echo WINTER_WEB_PREFLIGHT_OK
if [[ $mode == --check ]]; then exit; fi
stage=backup
install -d -m 700 "$(dirname "$b")"
mkdir -m 700 "$b"
cp -a "$t"/{before,after,head,status,run.sh,site.patch} "$b/"
echo "$sha" > "$b/sha"
echo "WINTER_WEB_BACKUP $b"
stage=publish; mutate=1
for f in "${files[@]}"; do
    equal "$site/$f" "$b/before/$f"
    put "$f" "$b/after/$f"
    equal "$site/$f" "$b/after/$f"
done
stage=verify
for n in 1 2 3 4 5; do
    fetch "?winter=$id-$n" "$t/live"
    if [[ $(grep -c 'class="plan-card winter-plan"' "$t/live") == 9 ]]; then break; fi
    sleep 2
done
[[ $(grep -c 'class="plan-card winter-plan"' "$t/live") == 9 ]]
grep -q '175 ₽' "$t/live"
grep -q '5 000 ₽' "$t/live"
for f in assets/winter-2027.webp assets/style.css assets/app.js; do
    fetch "$f?v=20261211" "$t/asset"
    cmp "$t/asset" "$site/$f"
done
mutate=0
echo WINTER_WEB_DEPLOY_OK
