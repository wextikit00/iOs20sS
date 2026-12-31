#!/usr/bin/env bash
set -euo pipefail

DEB_PATH="${1:-}"
if [[ -z "$DEB_PATH" || ! -f "$DEB_PATH" ]]; then
    echo "Usage: $0 <path/to/com.meow.ios20ss_X.Y.Z_iphoneos-arm64.deb>" >&2
    exit 1
fi

DEB_NAME="$(basename "$DEB_PATH")"
VERSION="$(printf '%s' "$DEB_NAME" | sed -E 's/^com\.meow\.ios20ss_([^_]+)_.*\.deb$/\1/')"
REPO_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ios20ss-repo.XXXXXX")"
trap 'rm -rf "$REPO_DIR"' EXIT

git clone --depth 1 https://github.com/wextikit00/ios20ss-repo.git "$REPO_DIR"
cp "$DEB_PATH" "$REPO_DIR/debs/$DEB_NAME"
(
    cd "$REPO_DIR"
    python3 build_repo.py
    git add -A
    if git diff --cached --quiet; then
        echo "No changes to publish."
        exit 0
    fi
    git -c user.name=wextikit00 -c user.email=355980206+wextikit00@users.noreply.github.com commit -m "Add iOs20sS $VERSION"
    git push
)

echo "Checking published Pages URLs..."
curl -fsSI "https://wextikit00.github.io/ios20ss-repo/debs/$DEB_NAME" | head -n 1 || true
curl -fsSL "https://wextikit00.github.io/ios20ss-repo/Packages" | grep -A 3 "Version: $VERSION" || true
