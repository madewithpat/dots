#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="$HOME"
SIMULATE=false

# Shell and OS are independent axes — see PLAN.md Conventions.
# omp is universal (the CLI has no OS constraint); ornith and omp-ggt stay
# Darwin-only — ornith is this Mac's local-LLM server, and omp-ggt hasn't been
# evaluated for Linux. paseo (the Paseo daemon) is Linux-only: on the Mac the
# desktop app bundles its own daemon.
UNIVERSAL=(git shell-common tmux herdr rex starship claude nvim worktrunk dvc scripts omp)
case "$(uname)" in
  Darwin) PACKAGES=("${UNIVERSAL[@]}" zsh ghostty ornith omp-ggt) ;;
  Linux)  PACKAGES=("${UNIVERSAL[@]}" bash paseo) ;;
  *)      PACKAGES=("${UNIVERSAL[@]}") ;;
esac

usage() {
  echo "Usage: $0 [--simulate] [package ...]"
  echo ""
  echo "  --simulate    Dry run — show what stow would do without changing anything"
  echo "  package ...   Stow only these packages (default: OS-appropriate set below)"
  echo ""
  echo "Default packages for $(uname): ${PACKAGES[*]}"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --simulate|-n) SIMULATE=true; shift ;;
    --help|-h) usage; exit 0 ;;
    --) shift; break ;;
    -*) echo "Unknown flag: $1"; usage; exit 1 ;;
    *) break ;;
  esac
done

# If extra positional args remain, use them as the package list
if [[ $# -gt 0 ]]; then
  PACKAGES=("$@")
fi

# --no-folding: without it, stow "folds" a package's only file into a
# symlink of its *parent directory* when that directory doesn't yet exist
# on the target (e.g. omp/.omp/agent/models.yml, the first time, became one
# symlink for the whole ~/.omp/agent directory). Fine for read-only config,
# but a real bug for any directory a tool also writes runtime state into —
# hit this for real with omp's session/model caches landing inside this git
# repo. Individual file symlinks only, always.
# --ignore: omp writes config.yml.lock beside the real (in-repo) config.yml its
# symlink points to; those runtime locks must not be stowed back into $HOME.
STOW_FLAGS=(--dir="$SCRIPT_DIR" --target="$TARGET" --verbose=1 --no-folding --ignore='\.lock$')
if $SIMULATE; then
  STOW_FLAGS+=(--simulate)
  echo "==> Simulating stow (no changes will be made)..."
else
  echo "==> Applying stow packages: ${PACKAGES[*]}"
fi

# paseo is copied, not stowed: the Paseo apps save settings (terminal and agent
# profiles, plugins, relay) into ~/.paseo/config.json, which would replace a
# symlink or write through it into this repo. A live copy that differs from the
# repo is kept as <file>.bak.<timestamp>. Edit paseo/ here, re-run stow.sh, then
# `paseo reload` (listen-address changes need `systemctl --user restart paseo`).
_install_copy() {
  local source="$1" target="$2" mode="$3" backup
  if $SIMULATE; then
    echo "COPY: $target (from ${source#"$SCRIPT_DIR"/})"
    return
  fi
  mkdir -p "$(dirname "$target")"
  [[ -L "$target" ]] && rm -f "$target"
  if [[ -f "$target" ]]; then
    cmp -s "$source" "$target" && return
    backup="$target.bak.$(date +%Y%m%d-%H%M%S)"
    cp -p "$target" "$backup"
    echo "BACKUP: $backup (live copy had local changes)"
  fi
  install -m "$mode" "$source" "$target"
  echo "COPY: $target"
}

STOW_PACKAGES=()
HAS_PASEO_PACKAGE=false
for package in "${PACKAGES[@]}"; do
  if [[ "$package" == "paseo" ]]; then
    HAS_PASEO_PACKAGE=true
  else
    STOW_PACKAGES+=("$package")
  fi
done

if ((${#STOW_PACKAGES[@]} > 0)); then
  stow "${STOW_FLAGS[@]}" "${STOW_PACKAGES[@]}"
fi

if $HAS_PASEO_PACKAGE; then
  echo "==> Copying Paseo daemon config and unit (not symlinked — see stow.sh for why)..."
  _install_copy "$SCRIPT_DIR/paseo/.paseo/config.json" "$TARGET/.paseo/config.json" 0600
  _install_copy "$SCRIPT_DIR/paseo/.config/systemd/user/paseo.service" "$TARGET/.config/systemd/user/paseo.service" 0644
  if ! $SIMULATE && command -v paseo &>/dev/null && systemctl --user show-environment &>/dev/null; then
    echo "==> Enabling Paseo daemon..."
    systemctl --user daemon-reload
    systemctl --user enable --now paseo.service
  fi
fi

if $SIMULATE; then
  echo "==> Simulation complete. Re-run without --simulate to apply."
else
  echo "==> Done. Run 'source ~/.bashrc' (Linux) or 'source ~/.zshrc' (macOS) to apply shell changes."
fi
