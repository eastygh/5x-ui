#!/usr/bin/env bash
# Local release helper for ghcr.io/eastygh/5x-ui. Compatible with macOS Bash 3.2.
set +x
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: ./build_docker.sh [--no-push] [suffix | vX.Y.Z[-suffix] | dev]
  ./build_docker.sh                  Build and push v<panel version>-mod and latest
  ./build_docker.sh -mod2            Use a different suffix (mod2 also works)
  ./build_docker.sh v3.13.5-mod2     Specify the complete release tag
  ./build_docker.sh dev              Build and push dev only
  ./build_docker.sh --no-push        Build and check locally, without login or latest

For push, set GHCR_USERNAME and GHCR_TOKEN (write:packages) in the repository
.env or environment. GITHUB_TOKEN is also accepted. Local .env takes priority.
HELP
}

fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }

cd "$(dirname "${BASH_SOURCE[0]}")"
image=ghcr.io/eastygh/5x-ui
platform=linux/amd64
push=true
selection=
for arg in "$@"; do
  case "$arg" in
    --help|-h) usage; exit 0 ;;
    --no-push) push=false ;;
    --*|''|-) fail "Invalid argument. See --help." ;;
    *) [[ -z "$selection" ]] || fail "Specify only one tag or suffix."
       selection=$arg ;;
  esac
done

base=$(<internal/config/version)
release='^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9][A-Za-z0-9.-]*)?$'
[[ v$base =~ $release ]] || fail "Invalid internal/config/version"
case "$selection" in
  '') tag="v${base%%-*}-mod" ;;
  dev) tag=dev ;;
  v[0-9]*) tag=$selection ;;
  latest) fail "latest is assigned automatically" ;;
  *) tag="v${base%%-*}-${selection#-}" ;;
esac
version=$base
if [[ $tag != dev ]]; then
  [[ $tag =~ $release && ${#tag} -le 128 ]] || fail "Invalid release tag or suffix"
  version=${tag#v}
fi

# Read only literal credentials. Never execute .env or export it to the build.
dotenv() {
  [[ -f .env ]] || return 0
  awk -v key="$1" '
    { sub(/^[[:space:]]*/, ""); sub(/^export[[:space:]]+/, "") }
    $0 ~ "^" key "[[:space:]]*=" {
      sub(/^[^=]*=[[:space:]]*/, "")
      sub(/[[:space:]]+#.*/, "")
      sub(/[[:space:]]*$/, "")
      q = substr($0, 1, 1)
      if ((q == "\"" || q == "\047") && substr($0, length($0)) == q)
        $0 = substr($0, 2, length($0)-2)
      value = $0
    }
    END { print value }
  ' .env
}

if $push; then
  token=$(dotenv GHCR_TOKEN)
  [[ -n $token ]] || token=$(dotenv GITHUB_TOKEN)
  token=${token:-${GHCR_TOKEN:-${GITHUB_TOKEN:-}}}
  [[ -n $token ]] || fail "Set GHCR_TOKEN in .env or the environment"
  username=$(dotenv GHCR_USERNAME)
  username=${username:-${GHCR_USERNAME:-eastygh}}
  [[ $username =~ ^[A-Za-z0-9-]+$ ]] || fail "Invalid GHCR_USERNAME"
fi
unset GHCR_TOKEN GITHUB_TOKEN

printf 'Building %s:%s (%s)\n' "$image" "$tag" "$platform"
docker buildx build --load --platform "$platform" --progress=plain \
  --build-arg "X_UI_ASSET_REFRESH=$(date +%s)" \
  --build-arg "X_UI_VERSION=$version" --tag "$image:$tag" .
actual=$(docker run --rm --network none --platform "$platform" \
  --entrypoint /app/x-ui "$image:$tag" -v)
[[ $actual == "$version" ]] || fail "Panel reports '$actual', expected '$version'"
printf 'Verified panel version %s\n' "$actual"
$push || exit 0

# Isolate registry credentials from Docker Desktop's saved logins. Use the same
# daemon as the build, including non-default contexts such as desktop-linux.
context=$(docker context show)
authdir=$(mktemp -d)
trap 'rm -rf "$authdir"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
contexts=${DOCKER_CONFIG:-$HOME/.docker}/contexts
if [[ -d $contexts ]]; then
  ln -s "$contexts" "$authdir/contexts"
fi
auth=$(printf '%s:%s' "$username" "$token" | base64 | tr -d '\r\n')
printf '{"auths":{"ghcr.io":{"auth":"%s"}}}\n' "$auth" > "$authdir/config.json"
unset auth token
push_tag() {
  docker --config "$authdir" --context "$context" push "$image:$1"
}
push_tag "$tag"
if [[ $tag != dev ]]; then
  docker tag "$image:$tag" "$image:latest"
  push_tag latest
fi
printf 'Published %s:%s\n' "$image" "$tag"
