#!/bin/bash
INSTALL_DIR="/Users/lnetto/elastic-agent"
ENV_FILE="${INSTALL_DIR}/elastic-agent.env"
PID_FILE="${INSTALL_DIR}/elastic-agent.pid"

# Source environment variables
if [[ -f "${ENV_FILE}" ]]; then
  source "${ENV_FILE}"
fi

# Check if already running
if [[ -f "${PID_FILE}" ]]; then
  PID=$(cat "${PID_FILE}")
  if kill -0 "$PID" 2>/dev/null; then
    echo "Elastic Agent is already running (PID: $PID)"
    exit 0
  fi
fi

# Start the agent
cd "${INSTALL_DIR}"
nohup ./elastic-agent run > "${INSTALL_DIR}/elastic-agent.log" 2>&1 &
echo $! > "${PID_FILE}"
echo "Elastic Agent started (PID: $(cat ${PID_FILE}))"
