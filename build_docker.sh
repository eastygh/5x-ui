#!/usr/bin/env bash
#
# build_docker.sh — Build and push 3x-ui Docker image (amd64) to GHCR.
#
# Prerequisites:
#   docker, git, bash
#
# Usage:
#   export GHCR_TOKEN="<github-personal-access-token>"
#   ./build_docker.sh              # uses version from config/version, tags :latest + :v3.2.8
#   ./build_docker.sh v3.3.0       # explicit version tag, baked into the panel UI version
#   ./build_docker.sh v3.12.0-mod  # same, with a suffix kept in the UI version
#   ./build_docker.sh dev          # tag as :dev (no :latest update)
#
# Credentials can come from three sources (checked in order):
#   1. .env file in the repo root     (e.g. GHCR_TOKEN=...)
#   2. Exported environment variable
#   3. GITHUB_TOKEN env var           (the variable used in GitHub Actions)
#   The token must have write:packages scope.
#
#   Classic PAT:  https://github.com/settings/tokens  → write:packages
#   Fine-grained: https://github.com/settings/tokens?type=beta
#                 → Repository access: this repo
#                 → Permissions: Write packages
#
# Username:
#   Auto-detected from:
#     1. GHCR_USERNAME env var
#     2. gh CLI        (gh auth status 2>&1)
#     3. git config    (git config github.user)
#     4. Falls back to asking interactively.

set -euo pipefail

# ---- Config -----------------------------------------------------------
IMAGE="ghcr.io/eastygh/5x-ui"
PLATFORM="linux/amd64"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION_FILE="$SCRIPT_DIR/internal/config/version"
ENV_FILE="$SCRIPT_DIR/.env"

# ---- Load .env ---------------------------------------------------------
if [[ -f "$ENV_FILE" ]]; then
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
  echo "[dotenv] Loaded $ENV_FILE"
fi

# ---- Version ----------------------------------------------------------
if [[ $# -ge 1 ]]; then
  TAG="$1"
else
  TAG="v$(<"$VERSION_FILE")"
fi

# Bake the release version into the panel binary: the UI reads it from
# internal/config/version, embedded at compile time inside the docker build.
# Only a vX.Y.Z tag, with an optional -suffix (e.g. v3.12.0-mod), touches the
# file; the previous content is restored on exit so the tree stays clean.
VERSION_FILE_BACKUP=""
if [[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9][A-Za-z0-9.-]*)?$ ]]; then
  VERSION_FILE_BACKUP="$(<"$VERSION_FILE")"
  printf '%s' "${TAG#v}" > "$VERSION_FILE"
  restore_version_file() {
    printf '%s' "$VERSION_FILE_BACKUP" > "$VERSION_FILE"
  }
  # EXIT alone misses SIGINT/SIGTERM (e.g. Ctrl+C during docker build), which
  # would leave the tree holding the release version.
  trap restore_version_file EXIT
  trap 'restore_version_file; exit 130' INT TERM
  echo "[version] $VERSION_FILE set to ${TAG#v} for this build"
fi

# ---- Token ------------------------------------------------------------
TOKEN="${GHCR_TOKEN:-${GITHUB_TOKEN:-}}"
if [[ -z "$TOKEN" ]]; then
  echo "ERROR: GHCR_TOKEN (or GITHUB_TOKEN) env var is not set."
  echo ""
  echo "Usage:"
  echo "  export GHCR_TOKEN=\"<your-github-token>\""
  echo "  $0 [tag]"
  echo ""
  echo "Create a token at: https://github.com/settings/tokens"
  echo "Required scope: write:packages"
  exit 1
fi

# ---- Username ---------------------------------------------------------
detect_username() {
  if [[ -n "${GHCR_USERNAME:-}" ]]; then
    echo "$GHCR_USERNAME"
    return
  fi
  # Try gh CLI
  if command -v gh &>/dev/null; then
    local u
    u="$(gh auth status 2>&1 | grep -oE 'Logged in to github.com as [^ ]+' | awk '{print $NF}' || true)"
    if [[ -n "$u" ]]; then
      echo "$u"
      return
    fi
  fi
  # Try git config
  local u
  u="$(git config github.user 2>/dev/null || true)"
  if [[ -n "$u" ]]; then
    echo "$u"
    return
  fi
  # Try git remote
  u="$(git config remote.origin.url 2>/dev/null | sed -nE 's|.*[:/]([^/]+)/[^/]+$|\1|p' || true)"
  if [[ -n "$u" ]]; then
    echo "$u"
    return
  fi
  echo ""
}

USERNAME="$(detect_username)"
if [[ -z "$USERNAME" ]]; then
  read -r -p "GitHub username: " USERNAME
fi
if [[ -z "$USERNAME" ]]; then
  echo "ERROR: could not determine GitHub username."
  exit 1
fi

# ---- Build ------------------------------------------------------------
echo "=============================================="
echo " 5X-UI Docker Build & Push (GHCR)"
echo "=============================================="
echo " Image:    $IMAGE"
echo " Tag:      $TAG"
echo " Platform: $PLATFORM"
echo " User:     $USERNAME"
echo "=============================================="
echo ""

cd "$SCRIPT_DIR"

echo "[1/3] Logging into ghcr.io ..."
echo "$TOKEN" | docker login ghcr.io -u "$USERNAME" --password-stdin
echo ""

echo "[2/3] Building image (platform: $PLATFORM) ..."
BUILD_TAGS=("--tag" "$IMAGE:$TAG")
if [[ "$TAG" != "dev" ]]; then
  BUILD_TAGS+=("--tag" "$IMAGE:latest")
fi
docker build \
  --progress=plain \
  --platform "$PLATFORM" \
  "${BUILD_TAGS[@]}" \
  .
echo ""

echo "[3/3] Pushing image ..."
docker push "$IMAGE:$TAG"
if [[ "$TAG" != "dev" ]]; then
  docker push "$IMAGE:latest"
fi
echo ""

echo "=============================================="
echo " Done: $IMAGE:$TAG"
if [[ "$TAG" != "dev" ]]; then
  echo "       $IMAGE:latest"
fi
echo "=============================================="
echo ""
echo "Pull it: docker pull $IMAGE:$TAG"
