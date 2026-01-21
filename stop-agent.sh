#!/bin/bash
INSTALL_DIR="/Users/lnetto/elastic-agent"
PID_FILE="${INSTALL_DIR}/elastic-agent.pid"

if [[ ! -f "${PID_FILE}" ]]; then
  echo "No PID file found. Agent may not be running."
  exit 1
fi

PID=$(cat "${PID_FILE}")
if kill -0 "$PID" 2>/dev/null; then
  echo "Stopping Elastic Agent (PID: $PID)…"
  kill "$PID"
  sleep 2

  # Force kill if still running
  if kill -0 "$PID" 2>/dev/null; then
    echo "Force stopping…"
    kill -9 "$PID"
  fi

  rm -f "${PID_FILE}"
  echo "Elastic Agent stopped."
else
  echo "Process $PID is not running."
  rm -f "${PID_FILE}"
fi
