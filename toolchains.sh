#!/usr/bin/env bash
# Install user-local rustup, nvm and Neovim without modifying stowed shell files.
set -Eeuo pipefail

NVIM_VERSION="v0.12.7"
NVIM_SRC="$HOME/.local/src/neovim"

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

# Debian 13 ships Neovim 0.10.4, which predates vim.pack (Neovim 0.12+).
# Build the pinned release into ~/.local so the stowed config runs unmodified.
if [[ -x "$HOME/.local/bin/nvim" ]] &&
  [[ "$("$HOME/.local/bin/nvim" --version 2>/dev/null | head -1)" == "NVIM ${NVIM_VERSION}" ]]; then
  echo "neovim ${NVIM_VERSION} already installed in $HOME/.local"
else
  rm -rf "$NVIM_SRC"
  mkdir -p "$HOME/.local/src"
  git clone --depth 1 --branch "$NVIM_VERSION" https://github.com/neovim/neovim "$NVIM_SRC"
  make -C "$NVIM_SRC" CMAKE_BUILD_TYPE=Release CMAKE_INSTALL_PREFIX="$HOME/.local"
  make -C "$NVIM_SRC" CMAKE_INSTALL_PREFIX="$HOME/.local" install
fi
