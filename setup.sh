#!/usr/bin/env bash
# Set up a local Python environment for the Acme dbt demo notebooks.
# Usage:  ./setup.sh                    notebook environment (.venv)
#         ./setup.sh --with-metricflow  also a separate .venv-mf with the `mf` command (Semantic Layer without dbt platform)
# It never reads or writes credentials. It only checks that they are in place.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"
WITH_MF=0
[ "${1:-}" = "--with-metricflow" ] && WITH_MF=1
VENV_DIR=".venv"
KERNEL_NAME="acme-dbt-demo"

ok()   { printf '  [ok]   %s\n' "$1"; }
warn() { printf '  [warn] %s\n' "$1"; WARNINGS=$((WARNINGS+1)); }
WARNINGS=0

echo "1. Python"
PY="$(command -v python3 || true)"
[ -n "$PY" ] || { echo "python3 not found. Install Python 3.9 or newer, then rerun."; exit 1; }
"$PY" - <<'PYCHECK' || { echo "Python 3.9 or newer is required."; exit 1; }
import sys
sys.exit(0 if sys.version_info >= (3, 9) else 1)
PYCHECK
ok "$("$PY" --version)"

echo "2. Virtual environment ($VENV_DIR)"
if [ ! -d "$VENV_DIR" ]; then
  "$PY" -m venv "$VENV_DIR"
  ok "created"
else
  ok "already exists"
fi
# shellcheck disable=SC1091
source "$VENV_DIR/bin/activate"

echo "3. Python packages"
python -m pip install --quiet --upgrade pip
# --prefer-binary: use a prebuilt wheel even if a newer release only ships source.
# Without it, Intel Macs try to compile the newest cryptography from source and need Rust.
python -m pip install --quiet --prefer-binary -r requirements.txt
ok "installed from requirements.txt"

echo "4. Jupyter kernel"
python -m ipykernel install --user --name "$KERNEL_NAME" --display-name "Acme dbt demo" >/dev/null
ok "kernel '$KERNEL_NAME' registered (pick it in Jupyter if asked)"

if [ "$WITH_MF" = "1" ]; then
  echo "4b. MetricFlow (.venv-mf, separate from dbt 2.0 so the two never share a PATH)"
  [ -d .venv-mf ] || "$PY" -m venv .venv-mf
  .venv-mf/bin/python -m pip install --quiet --upgrade pip
  .venv-mf/bin/python -m pip install --quiet --prefer-binary -r requirements-metricflow.txt
  .venv-mf/bin/mf --help >/dev/null 2>&1 && ok "mf installed at .venv-mf/bin/mf" || warn "mf did not install correctly"
fi

echo "5. dbt"
if command -v dbt >/dev/null 2>&1; then
  DBT_VERSION="$(dbt --version 2>&1 | head -n 1 || true)"
  ok "found: $DBT_VERSION"
  case "$DBT_VERSION" in
    *2.0.*) ;;
    *) warn "expected dbt 2.0.x (Fusion), the version Fivetran runs. Install it from the dbt docs." ;;
  esac
else
  warn "dbt not found on PATH. Install dbt 2.0.x (Fusion) and open a new terminal."
fi

echo "6. dbt connection"
PROFILE="${HOME}/.dbt/profiles.yml"
if [ -f "$PROFILE" ]; then
  ok "$PROFILE exists"
  grep -q "starter_project" "$PROFILE" || warn "no 'starter_project' profile in $PROFILE (dbt_project.yml uses profile: starter_project)"
else
  warn "$PROFILE not found. See DEMO_RUNBOOK.md section 1.3 for the profile."
fi
KEY="${SNOWFLAKE_PRIVATE_KEY_PATH:-$HOME/.snowflake/rsa_key.p8}"
[ -f "$KEY" ] && ok "private key file found" || warn "private key not found at $KEY"

echo "7. Environment variables (only needed for the optional Snowflake cells)"
for v in SNOWFLAKE_ACCOUNT SNOWFLAKE_USER SNOWFLAKE_PRIVATE_KEY_PATH SNOWFLAKE_ROLE SNOWFLAKE_WAREHOUSE; do
  if [ -n "${!v:-}" ]; then ok "$v is set"; else warn "$v is not set"; fi
done

cat <<MSG

Done with $WARNINGS warning(s). Warnings only matter for the parts of the notebook that use them.

To run the notebook:
  source $VENV_DIR/bin/activate
  export SNOWFLAKE_ACCOUNT=benvzev-fg31696 SNOWFLAKE_USER=DBT_DEV SNOWFLAKE_ROLE=DBT_DEV_ROLE SNOWFLAKE_WAREHOUSE=COMPUTE_WH
  export SNOWFLAKE_PRIVATE_KEY_PATH=\$HOME/.snowflake/rsa_key.p8
  jupyter lab notebooks/dbt_demo_walkthrough.ipynb
MSG
