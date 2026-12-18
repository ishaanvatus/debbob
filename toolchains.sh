#!/usr/bin/env bash
# Install user-local rustup and nvm without modifying stowed shell files.
set -Eeuo pipefail

if [[ "${EUID}" -eq 0 ]]; then
  echo "Run toolchains.sh as your normal user, not as root." >&2
  exit 1
fi

if [[ -x "$HOME/.cargo/bin/rustup" ]]; then
  echo "rustup already installed"
else
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs |
    sh -s -- -y --no-modify-path --profile default --default-toolchain stable
fi

export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [[ -s "$NVM_DIR/nvm.sh" ]]; then
  echo "nvm already installed in $NVM_DIR"
else
  curl -fsSL https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.8/install.sh |
    PROFILE=/dev/null bash
fi
