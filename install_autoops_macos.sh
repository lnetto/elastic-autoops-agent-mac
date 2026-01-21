#!/bin/bash
#
# Copyright Elasticsearch B.V. and/or licensed to Elasticsearch B.V. under one
# or more contributor license agreements. Licensed under the Elastic License
# 2.0; you may not use this file except in compliance with the Elastic License
# 2.0.
#

# Usage example:
# ./install_autoops_macos.sh \
#   --version 9.1.5 \
#   --token abc123 \
#   --ccm-api-key xyz789 \
#   --otel-endpoint https://otel-url.co:4318 \
#   --es-endpoint https://es-url.co:9200 \
#   --es-username myuser \
#   --es-password mypass \
#   --temp-resource-id my-es-cluster

# ---------------------------
# Capture script directory before any cd commands
# ---------------------------
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

# ---------------------------
# Configurable defaults
# ---------------------------
DOWNLOAD_URL="https://artifacts.elastic.co/downloads/beats/elastic-agent"
VERSION="9.1.5"
DO_NOT_DELETE=false
CACHE_DIR="${AUTOOPS_CACHE_DIR:-$HOME/.cache/elastic-agent-installer}"
INSTALL_DIR="${HOME}/elastic-agent"
ELASTIC_CLOUD_CONNECTED_MODE_API_URL=""

# Required (populated by flags)
AUTOOPS_ES_URL=""
AUTOOPS_OTEL_URL=""
AUTOOPS_TEMP_RESOURCE_ID=""
AUTOOPS_TOKEN=""
ELASTIC_CLOUD_CONNECTED_MODE_API_KEY=""

# Optional creds (user/pass OR api key)
AUTOOPS_ES_USERNAME=""
AUTOOPS_ES_PASSWORD=""
AUTOOPS_ES_API_KEY=""

# ---------------------------
# Parse args
# ---------------------------
while [[ "$#" -gt 0 ]]; do
  case $1 in
    --es-endpoint) AUTOOPS_ES_URL="$2"; shift 2;;
    --otel-endpoint) AUTOOPS_OTEL_URL="$2"; shift 2;;
    --token) AUTOOPS_TOKEN="$2"; shift 2;;
    --ccm-api-key) ELASTIC_CLOUD_CONNECTED_MODE_API_KEY="$2"; shift 2;;
    --ccm-api-url) ELASTIC_CLOUD_CONNECTED_MODE_API_URL="$2"; shift 2;;
    --temp-resource-id) AUTOOPS_TEMP_RESOURCE_ID="$2"; shift 2;;
    --es-username) AUTOOPS_ES_USERNAME="$2"; shift 2;;
    --es-password) AUTOOPS_ES_PASSWORD="$2"; shift 2;;
    --es-api-key) AUTOOPS_ES_API_KEY="$2"; shift 2;;
    --version) VERSION="$2"; shift 2;;
    --download-url) DOWNLOAD_URL="$2"; shift 2;;
    --cache-dir) CACHE_DIR="$2"; shift 2;;
    --install-dir) INSTALL_DIR="$2"; shift 2;;
    --do-not-delete) DO_NOT_DELETE=true; shift;;
    *) echo "Unknown parameter: $1"; exit 1;;
  esac
done

# ---------------------------
# Validate inputs
# ---------------------------
if [[ -z "$VERSION" ]]; then
  echo "Error: --version required"; exit 1
elif [[ -z "$AUTOOPS_TEMP_RESOURCE_ID" ]]; then
  echo "Error: --temp-resource-id required"; exit 1
elif [[ -z "$AUTOOPS_TOKEN" ]]; then
  echo "Error: --token required"; exit 1
elif [[ -z "$AUTOOPS_ES_URL" ]]; then
  echo "Error: --es-endpoint required"; exit 1
elif [[ -z "$AUTOOPS_OTEL_URL" ]]; then
  echo "Error: --otel-endpoint required"; exit 1
elif [[ -z "$ELASTIC_CLOUD_CONNECTED_MODE_API_KEY" ]]; then
  echo "Error: --ccm-api-key required"; exit 1
elif [[ -n "$AUTOOPS_ES_API_KEY" && ( -n "$AUTOOPS_ES_USERNAME" || -n "$AUTOOPS_ES_PASSWORD" ) ]]; then
  echo "Error: --es-api-key cannot be combined with --es-username/--es-password"; exit 1
elif [[ ( -n "$AUTOOPS_ES_USERNAME" && -z "$AUTOOPS_ES_PASSWORD" ) || ( -z "$AUTOOPS_ES_USERNAME" && -n "$AUTOOPS_ES_PASSWORD" ) ]]; then
  echo "Error: --es-username and --es-password must be provided together"; exit 1
fi

# ---------------------------
# Arch mapping to Elastic filenames
# ---------------------------
UNAME_ARCH="$(uname -m)"
case "$UNAME_ARCH" in
  x86_64|amd64) AGENT_ARCH="x86_64" ;;
  arm64) AGENT_ARCH="aarch64" ;;
  *)
    echo "Unsupported architecture: $UNAME_ARCH"
    echo "Supported: x86_64, arm64"
    exit 1
    ;;
esac

TAR_FILE="elastic-agent-${VERSION}-darwin-${AGENT_ARCH}.tar.gz"
CACHE_PATH="${CACHE_DIR}/${TAR_FILE}"

# ---------------------------
# Temp dir & cleanup
# ---------------------------
TEMP_DIR="$(mktemp -d)"
echo "Temporary directory: ${TEMP_DIR}"

if [ "$DO_NOT_DELETE" = false ]; then
  trap 'echo "Cleaning up ${TEMP_DIR}"; rm -rf "${TEMP_DIR}"' EXIT
fi

mkdir -p "${CACHE_DIR}"

# ---------------------------
# Download (with cache)
# ---------------------------
download_with_cache() {
  echo "Looking for cached package: ${CACHE_PATH}"
  if [[ -s "${CACHE_PATH}" ]]; then
    # Validate cached tarball
    if tar -tzf "${CACHE_PATH}" >/dev/null 2>&1; then
      echo "✅ Using cached ${TAR_FILE}"
      return 0
    else
      echo "⚠️  Cached file seems corrupted; re-downloading…"
      rm -f "${CACHE_PATH}"
    fi
  fi

  echo "Downloading Elastic Agent: ${TAR_FILE}"
  curl -fL --retry 3 --retry-delay 2 -o "${CACHE_PATH}" "${DOWNLOAD_URL}/${TAR_FILE}" || {
    echo "Error: download failed: ${DOWNLOAD_URL}/${TAR_FILE}"
    rm -f "${CACHE_PATH}"
    exit 1
  }

  # Validate fresh download
  if ! tar -tzf "${CACHE_PATH}" >/dev/null 2>&1; then
    echo "Error: downloaded tarball is invalid (${CACHE_PATH})"
    rm -f "${CACHE_PATH}"
    exit 1
  fi
}

download_with_cache

# Work from temp dir, copy cached tar there
cd "${TEMP_DIR}"
cp "${CACHE_PATH}" "./${TAR_FILE}"

echo "Extracting ${TAR_FILE}…"
tar xzf "${TAR_FILE}" >/dev/null

AGENT_DIR="elastic-agent-${VERSION}-darwin-${AGENT_ARCH}"
if [[ ! -d "${AGENT_DIR}" ]]; then
  echo "Error: expected directory ${AGENT_DIR} after extraction"
  exit 1
fi

# ---------------------------
# Install to user directory
# ---------------------------
echo "Installing Elastic Agent to ${INSTALL_DIR}…"

# Remove old installation if it exists
if [[ -d "${INSTALL_DIR}" ]]; then
  echo "Removing existing installation at ${INSTALL_DIR}…"
  # Stop agent if running
  if [[ -f "${INSTALL_DIR}/elastic-agent.pid" ]]; then
    PID=$(cat "${INSTALL_DIR}/elastic-agent.pid" 2>/dev/null)
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
      echo "Stopping running agent (PID: $PID)…"
      kill "$PID"
      sleep 2
    fi
  fi
  rm -rf "${INSTALL_DIR}"
fi

# Create installation directory
mkdir -p "${INSTALL_DIR}"

# Copy agent files to installation directory
echo "Copying agent files…"
cp -R "${AGENT_DIR}"/* "${INSTALL_DIR}/"

cd "${INSTALL_DIR}"

# ---------------------------
# Prepare config
# ---------------------------
if [[ ! -s "./otel_samples/autoops_es.yml" ]]; then
  echo "Error: Missing otel_samples/autoops_es.yml for version [${VERSION}]"
  exit 1
fi

cp ./otel_samples/autoops_es.yml elastic-agent.yml

# ---------------------------
# Create environment file
# ---------------------------
echo "Creating environment configuration…"
ENV_FILE="${INSTALL_DIR}/elastic-agent.env"

cat > "${ENV_FILE}" <<EOF
export AUTOOPS_ES_URL="${AUTOOPS_ES_URL}"
export AUTOOPS_OTEL_URL="${AUTOOPS_OTEL_URL}"
export AUTOOPS_TOKEN="${AUTOOPS_TOKEN}"
export AUTOOPS_TEMP_RESOURCE_ID="${AUTOOPS_TEMP_RESOURCE_ID}"
export ELASTIC_CLOUD_CONNECTED_MODE_API_KEY="${ELASTIC_CLOUD_CONNECTED_MODE_API_KEY}"
export ELASTIC_CLOUD_CONNECTED_MODE_API_URL="${ELASTIC_CLOUD_CONNECTED_MODE_API_URL}"
export AUTOOPS_ES_USERNAME="${AUTOOPS_ES_USERNAME}"
export AUTOOPS_ES_PASSWORD="${AUTOOPS_ES_PASSWORD}"
export AUTOOPS_ES_API_KEY="${AUTOOPS_ES_API_KEY}"
EOF

# ---------------------------
# Create startup script in the source directory
# ---------------------------
STARTUP_SCRIPT="${SCRIPT_DIR}/start-agent.sh"

cat > "${STARTUP_SCRIPT}" <<EOF
#!/bin/bash
INSTALL_DIR="${INSTALL_DIR}"
ENV_FILE="\${INSTALL_DIR}/elastic-agent.env"
PID_FILE="\${INSTALL_DIR}/elastic-agent.pid"

# Source environment variables
if [[ -f "\${ENV_FILE}" ]]; then
  source "\${ENV_FILE}"
fi

# Check if already running
if [[ -f "\${PID_FILE}" ]]; then
  PID=\$(cat "\${PID_FILE}")
  if kill -0 "\$PID" 2>/dev/null; then
    echo "Elastic Agent is already running (PID: \$PID)"
    exit 0
  fi
fi

# Start the agent
cd "\${INSTALL_DIR}"
nohup ./elastic-agent run > "\${INSTALL_DIR}/elastic-agent.log" 2>&1 &
echo \$! > "\${PID_FILE}"
echo "Elastic Agent started (PID: \$(cat \${PID_FILE}))"
EOF

chmod +x "${STARTUP_SCRIPT}"

# ---------------------------
# Create stop script in the source directory
# ---------------------------
STOP_SCRIPT="${SCRIPT_DIR}/stop-agent.sh"

cat > "${STOP_SCRIPT}" <<EOF
#!/bin/bash
INSTALL_DIR="${INSTALL_DIR}"
PID_FILE="\${INSTALL_DIR}/elastic-agent.pid"

if [[ ! -f "\${PID_FILE}" ]]; then
  echo "No PID file found. Agent may not be running."
  exit 1
fi

PID=\$(cat "\${PID_FILE}")
if kill -0 "\$PID" 2>/dev/null; then
  echo "Stopping Elastic Agent (PID: \$PID)…"
  kill "\$PID"
  sleep 2

  # Force kill if still running
  if kill -0 "\$PID" 2>/dev/null; then
    echo "Force stopping…"
    kill -9 "\$PID"
  fi

  rm -f "\${PID_FILE}"
  echo "Elastic Agent stopped."
else
  echo "Process \$PID is not running."
  rm -f "\${PID_FILE}"
fi
EOF

chmod +x "${STOP_SCRIPT}"

# ---------------------------
# Start the agent manually
# ---------------------------
echo "Starting Elastic Agent…"
"${STARTUP_SCRIPT}"

echo ""
echo "✅ Installation complete!"
echo ""
echo "Installation directory: ${INSTALL_DIR}"
echo ""
echo "Management commands:"
echo "  Start:  ${STARTUP_SCRIPT}"
echo "  Stop:   ${STOP_SCRIPT}"
echo "  Status: ps aux | grep elastic-agent"
echo ""
echo "Logs:"
echo "  Agent:  tail -f ${INSTALL_DIR}/elastic-agent.log"
echo ""
echo "Cache: ${CACHE_PATH}"
echo ""
echo "Optional: To set up auto-start on login, run:"
echo "  ./setup-launchd.sh"
