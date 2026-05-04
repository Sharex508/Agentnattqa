#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

echo "Bootstrapping NATTQA snapshot from ${ROOT_DIR}"

if [[ ! -d ".venv" ]]; then
  echo "Creating virtual environment..."
  python3 -m venv .venv
fi

echo "Activating virtual environment..."
# shellcheck disable=SC1091
source .venv/bin/activate

echo "Upgrading pip..."
python -m pip install --upgrade pip

echo "Installing Python dependencies..."
pip install -r requirements.txt

echo "Installing Playwright Chromium runtime..."
python -m playwright install chromium

echo
echo "Snapshot bootstrap complete."
echo
echo "Next steps:"
echo "1. Authenticate Salesforce orgs again on this laptop as needed."
echo "   Example: sf org login web --alias NATTQA --instance-url https://test.salesforce.com"
echo "2. Start the backend in terminal 1:"
echo "   cd \"${ROOT_DIR}\" && source .venv/bin/activate && ./scripts/start_api.sh"
echo "3. Start ngrok in terminal 2:"
echo "   cd \"${ROOT_DIR}\" && source .venv/bin/activate && ./scripts/start_ngrok.sh"
echo "4. Validate locally:"
echo "   curl http://127.0.0.1:8001/sf-repo-ai/health"
echo "5. Then refresh the Salesforce Agent Workbench page."
