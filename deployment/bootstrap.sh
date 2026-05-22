#!/bin/bash
# ------------------------------------------------------------------------------
# Alchemyst AI / iii.dev DevOps Deployment Bootstrapper
# ------------------------------------------------------------------------------
# Usage:
#   ./bootstrap.sh --role [gateway|ts-worker|python-worker] --gateway-ip [IP]
# ------------------------------------------------------------------------------

set -e

ROLE=""
GATEWAY_IP="127.0.0.1"

# Parse CLI arguments
while [[ "$#" -gt 0 ]]; do
    case $1 in
        --role) ROLE="$2"; shift ;;
        --gateway-ip) GATEWAY_IP="$2"; shift ;;
        *) echo "Unknown parameter passed: $1"; exit 1 ;;
    esac
    shift
done

if [[ -z "$ROLE" ]]; then
    echo "ERROR: --role is required. Must be one of: gateway, ts-worker, python-worker"
    exit 1
fi

echo "=========================================================="
echo "Initializing Alchemyst DevOps Node Bootstrapper"
echo "Role: $ROLE"
echo "Gateway Private IP: $GATEWAY_IP"
echo "=========================================================="

# ------------------------------------------------------------------------------
# 1. Bootstrapping GATEWAY VM
# ------------------------------------------------------------------------------
if [[ "$ROLE" == "gateway" ]]; then
    echo "Installing system packages..."
    sudo apt-get update -y
    sudo apt-get install -y git curl build-essential

    echo "Downloading and installing iii CLI..."
    curl -fsSL https://install.iii.dev/iii/main/install.sh | sh

    echo "Creating directory structures..."
    sudo mkdir -p /etc/iii
    sudo mkdir -p /var/lib/iii/data

    # Copying engine configuration
    echo "Writing engine config.yaml..."
    sudo tee /etc/iii/config.yaml > /dev/null << 'ENGINE_CFG'
workers:
  - name: iii-worker-manager
    config:
      host: 0.0.0.0
      port: 49134

  - name: iii-state
    config:
      adapter:
        name: kv
        config:
          store_method: file_based
          file_path: /var/lib/iii/data/state_store.db

  - name: iii-http
    config:
      host: 0.0.0.0
      port: 3111
      default_timeout: 30000

  - name: iii-observability
    config:
      enabled: true
      service_name: iii
      exporter: memory
      memory_max_spans: 10000
      metrics_enabled: true
      metrics_exporter: memory
      logs_enabled: true
      logs_exporter: memory
      logs_console_output: true
      sampling_ratio: 1.0

  - name: iii-queue
    config:
      adapter:
        name: builtin
ENGINE_CFG

    # Writing engine service configuration
    echo "Registering systemd iii-engine.service..."
    sudo tee /etc/systemd/system/iii-engine.service > /dev/null << 'SYSTEMD_ENG'
[Unit]
Description=iii Engine Routing Hub
After=network.target

[Service]
ExecStart=/usr/local/bin/iii --config /etc/iii/config.yaml
WorkingDirectory=/var/lib/iii
Restart=always
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SYSTEMD_ENG

    echo "Starting and enabling engine daemon..."
    sudo systemctl daemon-reload
    sudo systemctl enable iii-engine
    sudo systemctl restart iii-engine
    echo "SUCCESS: Gateway Engine is now running!"

# ------------------------------------------------------------------------------
# 2. Bootstrapping TYPESCRIPT WORKER VM
# ------------------------------------------------------------------------------
elif [[ "$ROLE" == "ts-worker" ]]; then
    echo "Installing system node environment..."
    sudo apt-get update -y
    curl -fsSL https://deb.nodesource.com/setup_22.x | sudo bash -
    sudo apt-get install -y nodejs git build-essential

    echo "Recreating deployment folder..."
    sudo mkdir -p /opt/quickstart/workers/caller-worker

    # Write ts worker systemd service file dynamically targeting gateway IP
    echo "Registering systemd caller-worker.service..."
    sudo tee /etc/systemd/system/caller-worker.service > /dev/null << SYSTEMD_TS
[Unit]
Description=iii TypeScript Caller Worker
After=network.target

[Service]
Environment=III_URL=ws://$GATEWAY_IP:49134
ExecStart=/usr/bin/npm run dev
WorkingDirectory=/opt/quickstart/workers/caller-worker
Restart=always
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SYSTEMD_TS

    echo "Please copy the TypeScript caller-worker codebase files to '/opt/quickstart/workers/caller-worker'."
    echo "Then run: cd /opt/quickstart/workers/caller-worker && npm install"
    echo "And start the service: sudo systemctl enable --now caller-worker"

# ------------------------------------------------------------------------------
# 3. Bootstrapping PYTHON WORKER VM
# ------------------------------------------------------------------------------
elif [[ "$ROLE" == "python-worker" ]]; then
    echo "Installing system python environment..."
    sudo apt-get update -y
    sudo apt-get install -y python3 python3-pip python3-venv git build-essential

    echo "Recreating deployment folder..."
    sudo mkdir -p /opt/quickstart/workers/math-worker

    # Write python worker systemd service file dynamically targeting gateway IP
    echo "Registering systemd math-worker.service..."
    sudo tee /etc/systemd/system/math-worker.service > /dev/null << SYSTEMD_PY
[Unit]
Description=iii Python Math Worker
After=network.target

[Service]
Environment=III_URL=ws://$GATEWAY_IP:49134
ExecStart=/opt/quickstart/workers/math-worker/venv/bin/python math_worker.py
WorkingDirectory=/opt/quickstart/workers/math-worker
Restart=always
RestartSec=5
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
SYSTEMD_PY

    echo "Please copy the Python math-worker codebase files to '/opt/quickstart/workers/math-worker'."
    echo "Then configure virtual environment: cd /opt/quickstart/workers/math-worker && python3 -m venv venv && ./venv/bin/pip install -r requirements.txt"
    echo "And start the service: sudo systemctl enable --now math-worker"
fi
