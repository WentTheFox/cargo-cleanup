#!/bin/sh
# Symlinks the prune script into ~/.local/bin and enables the daily systemd user timer.
# The links point into this checkout, so `git pull` updates the live script. Safe to re-run.
set -e
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$HOME/.local/bin" "$HOME/.config/systemd/user"
ln -sfn "$here/cargo-build-prune" "$HOME/.local/bin/cargo-build-prune"
ln -sfn "$here/systemd/cargo-build-prune.service" "$HOME/.config/systemd/user/cargo-build-prune.service"
ln -sfn "$here/systemd/cargo-build-prune.timer" "$HOME/.config/systemd/user/cargo-build-prune.timer"
chmod +x "$here/cargo-build-prune"
systemctl --user daemon-reload
systemctl --user enable --now cargo-build-prune.timer
systemctl --user list-timers cargo-build-prune.timer --no-pager
if [ ! -e "$HOME/.cargo/config.toml" ]; then cp "$here/../cargo-config.example.toml" "$HOME/.cargo/config.toml"; echo "created ~/.cargo/config.toml"; else echo "~/.cargo/config.toml exists, left alone (see cargo-config.example.toml)"; fi
