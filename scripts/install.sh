#!/usr/bin/env bash
set -eu

REPO="${VAPOR_CLAUDE_RESET_REPO:-vaportown/vapor-plugin-claude-reset}"
APP_NAME="VaporClaudeReset.app"
BINARY_NAME="vapor-plugin-claude-reset"

APP_DIR="${APP_DIR:-$HOME/Applications}"
INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
PLUGIN_DIR="${PLUGIN_DIR:-$HOME/.config/vapor/plugins/claude-reset}"
FROM_RELEASE=false
RELEASE_VERSION=""

usage() {
    cat <<'EOF'
Usage: install.sh [options]

Install VaporClaudeReset.app into <app-dir>, symlink vapor-plugin-claude-reset
into <prefix>, and write the Vapor plugin manifest.

When piped via `curl ... | sh` (or when `--from-release` is passed), downloads
the signed macOS release from GitHub Releases and verifies its SHA-256 checksum.
When run from a local git checkout without `--from-release`, builds from source.

Options:
  --app-dir <dir>     App bundle directory (default: ~/Applications or $APP_DIR)
  --prefix <dir>      CLI symlink directory (default: ~/.local/bin or $INSTALL_DIR)
  --from-release      Download prebuilt GitHub Release instead of building from source
  --version <ver>     Install a specific release version (implies --from-release)
  -h, --help          Show this help message
EOF
}

expand_tilde() {
    case "$1" in
        "~") printf '%s\n' "$HOME" ;;
        "~/"*) printf '%s/%s\n' "$HOME" "${1#~/}" ;;
        *) printf '%s\n' "$1" ;;
    esac
}

while [ $# -gt 0 ]; do
    case "$1" in
        --app-dir)
            [ $# -ge 2 ] || { echo "error: --app-dir requires a directory argument" >&2; exit 1; }
            APP_DIR="$2"
            shift 2
            ;;
        --prefix)
            [ $# -ge 2 ] || { echo "error: --prefix requires a directory argument" >&2; exit 1; }
            INSTALL_DIR="$2"
            shift 2
            ;;
        --from-release)
            FROM_RELEASE=true
            shift
            ;;
        --version)
            [ $# -ge 2 ] || { echo "error: --version requires a version argument" >&2; exit 1; }
            RELEASE_VERSION="${2#v}"
            FROM_RELEASE=true
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown option '$1'" >&2
            usage >&2
            exit 1
            ;;
    esac
done

if [ "$(uname -s)" != "Darwin" ]; then
    echo "error: vapor-plugin-claude-reset requires macOS 14.0+ (WKWebView)" >&2
    exit 1
fi

REPO_ROOT=""
SCRIPT_DIR=""
if [ -f "$0" ]; then
    SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
    CANDIDATE_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
    if [ -f "$CANDIDATE_ROOT/Package.swift" ] && [ -f "$CANDIDATE_ROOT/scripts/bundle-app.sh" ]; then
        REPO_ROOT="$CANDIDATE_ROOT"
    fi
fi

if [ -z "$REPO_ROOT" ]; then
    FROM_RELEASE=true
fi

APP_DIR="$(expand_tilde "$APP_DIR")"
INSTALL_DIR="$(expand_tilde "$INSTALL_DIR")"
PLUGIN_DIR="$(expand_tilde "$PLUGIN_DIR")"

mkdir -p "$APP_DIR" "$INSTALL_DIR" "$PLUGIN_DIR"
APP_DIR="$(cd "$APP_DIR" && pwd)"
INSTALL_DIR="$(cd "$INSTALL_DIR" && pwd)"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

if [ "$FROM_RELEASE" = "true" ]; then
    if [ -n "$RELEASE_VERSION" ]; then
        TAG="v${RELEASE_VERSION}"
        VERSION="$RELEASE_VERSION"
    else
        echo "==> Resolving latest release for ${REPO}..."
        LATEST_URL="$(curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/${REPO}/releases/latest")"
        case "$LATEST_URL" in
            */releases/tag/*)
                TAG="${LATEST_URL##*/}"
                VERSION="${TAG#v}"
                ;;
            *)
                echo "error: no GitHub Release found for ${REPO}" >&2
                exit 1
                ;;
        esac
    fi

    ARCHIVE_NAME="VaporClaudeReset-${VERSION}-macos.zip"
    BASE_URL="https://github.com/${REPO}/releases/download/${TAG}"

    echo "==> Downloading ${ARCHIVE_NAME} (${TAG})..."
    curl -fsSL "${BASE_URL}/${ARCHIVE_NAME}" -o "${STAGE_DIR}/${ARCHIVE_NAME}"
    curl -fsSL "${BASE_URL}/SHA256SUMS" -o "${STAGE_DIR}/SHA256SUMS"

    echo "==> Verifying SHA-256 checksum..."
    (
        cd "$STAGE_DIR"
        shasum -a 256 -c SHA256SUMS
    )

    mkdir -p "${STAGE_DIR}/extracted"
    ditto -x -k "${STAGE_DIR}/${ARCHIVE_NAME}" "${STAGE_DIR}/extracted"
    BUNDLED_APP="${STAGE_DIR}/extracted/${APP_NAME}"
    if [ ! -d "$BUNDLED_APP" ]; then
        echo "error: expected ${APP_NAME} inside ${ARCHIVE_NAME}" >&2
        exit 1
    fi
else
    echo "==> Building ${BINARY_NAME} (release)..."
    (
        cd "$REPO_ROOT"
        swift build -c release
    )

    BUILT_BIN="${REPO_ROOT}/.build/release/${BINARY_NAME}"
    if [ ! -x "$BUILT_BIN" ]; then
        echo "error: expected built binary at ${BUILT_BIN}" >&2
        exit 1
    fi

    "${SCRIPT_DIR}/bundle-app.sh" --binary "$BUILT_BIN" --out "$STAGE_DIR"
    BUNDLED_APP="${STAGE_DIR}/${APP_NAME}"
fi

APP_DEST="${APP_DIR%/}/${APP_NAME}"
APP_BIN="${APP_DEST}/Contents/MacOS/${BINARY_NAME}"

rm -rf "$APP_DEST"
ditto "$BUNDLED_APP" "$APP_DEST"
echo "==> Installed ${APP_DEST}"

ln -sfn "$APP_BIN" "${INSTALL_DIR}/${BINARY_NAME}"
echo "==> Symlinked ${INSTALL_DIR}/${BINARY_NAME} -> ${APP_BIN}"

cat > "${PLUGIN_DIR}/plugin.toml" <<'EOF'
name = "claude-reset"
command = ["vapor-plugin-claude-reset"]
mode = "hook"
events = ["reset_eligible"]
capabilities = ["claim_reset:claude"]
timeout_secs = 90
max_concurrency = 1
enabled = true
EOF

echo "==> Wrote plugin manifest to ${PLUGIN_DIR}/plugin.toml"
echo "Sign in an account with: ${BINARY_NAME} login <account-id>"
