#!/usr/bin/env bash
# Exercise the local release flow with fake credentials and no Docker daemon.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir -p internal/config
cp "$root/build_docker.sh" .
printf '3.13.5\n' > internal/config/version
cp internal/config/version original
export PATH="$tmp:$PATH" TMPDIR="$tmp"
unset GHCR_TOKEN GITHUB_TOKEN GHCR_USERNAME
cat > docker <<'MOCK'
#!/usr/bin/env bash
set -eu
[[ -z ${GHCR_TOKEN:-} && -z ${GITHUB_TOKEN:-} ]]
echo "$*" >> calls
case "$1" in
  buildx) [[ $* == *"X_UI_VERSION=$expected "* ]] ;;
  run) echo "${reported:-$expected}" ;;
  context) echo desktop-linux ;;
  --config)
    [[ $3 == --context && $4 == desktop-linux && $5 == push ]]
    grep -Fq "$(printf 'tester:dummy' | base64)" "$2/config.json"
    echo "$2" > authpath
    [[ -z ${fail_push:-} ]] ;;
  tag) ;;
  *) exit 1 ;;
esac
MOCK
chmod +x docker
export expected=3.13.5-mod
./build_docker.sh --no-push
[[ $(wc -l < calls) -eq 2 ]]
if ./build_docker.sh; then exit 1; fi
cat > .env <<'ENV'
GHCR_USERNAME='tester'
export GHCR_TOKEN="dummy" # local test
OTHER=$(touch executed)
ENV
for selection in default -mod2 v3.13.5-mod3 dev; do
  : > calls
  case $selection in
    default) set --; expected=3.13.5-mod ;;
    dev) set -- dev; expected=3.13.5 ;;
    *) set -- "$selection"; expected=3.13.5-${selection##*-} ;;
  esac
  ./build_docker.sh "$@"
  tag=v$expected
  if [[ $selection == dev ]]; then
    tag=dev
    ! grep -q ':latest' calls || exit 1
  else
    grep -q 'push ghcr.io/eastygh/5x-ui:latest$' calls
  fi
  grep -q "push ghcr.io/eastygh/5x-ui:$tag$" calls
  [[ ! -e $(cat authpath) && ! -e executed ]]
  cmp original internal/config/version
done
export expected=3.13.5-mod
: > calls
if ./build_docker.sh v3.bad; then exit 1; fi
[[ ! -s calls ]]
if reported=wrong ./build_docker.sh; then exit 1; fi
if grep -q push calls; then exit 1; fi
if fail_push=1 ./build_docker.sh; then exit 1; fi
[[ ! -e $(cat authpath) ]]
if grep -q ':latest' calls; then exit 1; fi
echo 'Docker release tests passed'
