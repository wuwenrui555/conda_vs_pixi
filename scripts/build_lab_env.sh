#!/usr/bin/env bash
# Build an immutable lab-shared conda env from a pixi-managed git repo.
#
# Usage:
#   build_lab_env.sh <git-repo-url> <tag>
#
# Example:
#   sudo build_lab_env.sh git@github.com:JiangLab/inframe.git v0.5.6
#
# Result:
#   /opt/miniforge3/envs/lab-inframe-0.5.6   (read-only, chmod a-w)
#   Jupyter kernel registered as "inframe v0.5.6"
#
# Prerequisites:
#   - pixi installed and on $PATH
#   - sudo privileges to write under /opt/miniforge3
#   - the target git repo has a pixi.toml/pyproject.toml + pixi.lock at the given tag

set -euo pipefail

# -------- arg parsing --------
if [[ $# -ne 2 ]]; then
    echo "Usage: $0 <git-repo-url> <tag>" >&2
    exit 2
fi

REPO_URL=$1
TAG=$2
ENV_BASE=${ENV_BASE:-/opt/miniforge3/envs}
KERNEL_PREFIX=${KERNEL_PREFIX:-/opt/miniforge3}

REPO_NAME=$(basename "${REPO_URL%.git}")          # inframe
VERSION=${TAG#v}                                  # 0.5.6
ENV_NAME="lab-${REPO_NAME}-${VERSION}"            # lab-inframe-0.5.6
ENV_PATH="${ENV_BASE}/${ENV_NAME}"
DISPLAY_NAME="${REPO_NAME} ${TAG}"

# -------- preflight checks --------
if [[ -e "$ENV_PATH" ]]; then
    echo "ERROR: $ENV_PATH already exists. Delete it explicitly if you want to rebuild." >&2
    exit 1
fi

command -v pixi >/dev/null 2>&1 || {
    echo "ERROR: pixi not found on PATH. Install: https://pixi.sh/latest/" >&2
    exit 1
}

if ! sudo -n true 2>/dev/null; then
    echo "INFO: sudo will prompt for your password."
fi

# -------- work in a temp dir, clean up on exit --------
WORK=$(mktemp -d)
trap "rm -rf $WORK" EXIT

echo ">>> Cloning $REPO_URL at $TAG ..."
git clone --depth 1 --branch "$TAG" "$REPO_URL" "$WORK/src"

cd "$WORK/src"

# Sanity: ensure pixi.lock exists at this tag (or pyproject + pixi section).
if [[ ! -f pixi.lock && ! -f pixi.toml && ! -f pyproject.toml ]]; then
    echo "ERROR: no pixi.lock / pixi.toml / pyproject.toml at $TAG" >&2
    exit 1
fi

# -------- build the env via pixi --------
echo ">>> Running pixi install (this materializes the env from pixi.lock) ..."
pixi install

# pixi puts the env at .pixi/envs/default by default
SRC_ENV="$WORK/src/.pixi/envs/default"
if [[ ! -d "$SRC_ENV" ]]; then
    echo "ERROR: pixi did not produce expected env at $SRC_ENV" >&2
    exit 1
fi

# -------- move env into /opt/miniforge3/envs/ --------
echo ">>> Moving env to $ENV_PATH ..."
sudo mkdir -p "$ENV_BASE"
sudo mv "$SRC_ENV" "$ENV_PATH"

# Conda env metadata expects the prefix path to match. Run conda-meta surgery
# if the env contains conda-meta that hardcodes paths. Pixi 0.30+ already
# writes prefix-relative metadata, so usually nothing to fix. If you hit
# 'CondaPrefixError', uncomment:
# sudo "$ENV_PATH/bin/conda-unpack" 2>/dev/null || true

# -------- register as global Jupyter kernel --------
if [[ -x "$ENV_PATH/bin/python" ]]; then
    if "$ENV_PATH/bin/python" -c "import ipykernel" 2>/dev/null; then
        echo ">>> Registering Jupyter kernel: $ENV_NAME ..."
        sudo "$ENV_PATH/bin/python" -m ipykernel install \
            --prefix "$KERNEL_PREFIX" \
            --name "$ENV_NAME" \
            --display-name "$DISPLAY_NAME"
    else
        echo "WARN: ipykernel not in env, skipping Jupyter kernel registration."
        echo "      Add 'ipykernel' to your pixi deps if you want notebook integration."
    fi
fi

# -------- lock down: chmod -R a-w --------
echo ">>> Locking permissions (chmod -R a-w) ..."
sudo chmod -R a-w "$ENV_PATH"

# -------- summary --------
cat <<EOF

==============================================================================
SUCCESS

  Env name     : $ENV_NAME
  Env path     : $ENV_PATH  (read-only, chmod a-w)
  Activate     : conda activate $ENV_NAME
  Notebook     : Jupyter kernel "$DISPLAY_NAME" registered globally

To rebuild later (e.g., new tag):
  sudo $0 $REPO_URL <new-tag>

To remove this env:
  sudo chmod -R u+w $ENV_PATH
  sudo rm -rf $ENV_PATH
  sudo rm -rf $KERNEL_PREFIX/share/jupyter/kernels/$ENV_NAME
==============================================================================
EOF
