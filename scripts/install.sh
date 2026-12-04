#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

BIN_DIR="${HOME}/.local/bin"
PLUGIN_DIR="${HOME}/.config/vapor/plugins/claude-reset"
BINARY_NAME="vapor-plugin-claude-reset"

echo "Building ${BINARY_NAME} (release)..."
swift build --package-path "${REPO_ROOT}" -c release

BUILT_BIN="${REPO_ROOT}/.build/release/${BINARY_NAME}"
if [[ ! -x "${BUILT_BIN}" ]]; then
  echo "error: expected built binary at ${BUILT_BIN}" >&2
  exit 1
fi

mkdir -p "${BIN_DIR}" "${PLUGIN_DIR}"
install -m 755 "${BUILT_BIN}" "${BIN_DIR}/${BINARY_NAME}"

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

echo "Installed binary to ${BIN_DIR}/${BINARY_NAME}"
echo "Wrote plugin manifest to ${PLUGIN_DIR}/plugin.toml"
echo "Sign in an account with: ${BINARY_NAME} login <account-id>"
