#!/usr/bin/env bash
# Per-user apps that are not plain pacman packages. Run as root, with network:
#   bash user-apps.sh USERNAME
# Called by chroot.sh during the install; can be re-run later on the installed system.
# Each step is independent: a failure is reported and the next step still runs.
set -uo pipefail

U=${1:?usage: user-apps.sh USERNAME}
H=$(getent passwd "$U" | cut -d: -f6)
[[ -d $H ]] || { echo "user-apps: no home for $U" >&2; exit 1; }
FAILED=()

as_user() { runuser -u "$U" -- env -i HOME="$H" USER="$U" LOGNAME="$U" SHELL=/bin/bash \
              PATH="$H/.local/bin:/usr/local/bin:/usr/bin" TERM=dumb bash -c "cd ~ && $1"; }
step() { local name=$1; shift
         echo "==> $name"
         if "$@"; then echo "    ok"; else echo "    FAILED: $name"; FAILED+=("$name"); fi; }

shell_setup() {   # prompt, aliases, PATH, nvm: all in ~/.config/bash/bashrc (from dotfiles)
  sed -i '/^# arch-setup:/,$d' "$H/.bashrc"
  printf '%s\n' '# arch-setup: prompt, aliases, PATH, nvm (edit ~/.config/bash/bashrc)' \
                 '[ -r ~/.config/bash/bashrc ] && . ~/.config/bash/bashrc' >> "$H/.bashrc"
  chown "$U:$U" "$H/.bashrc"
}

node_lts() {
  as_user 'mkdir -p ~/.nvm && source /usr/share/nvm/init-nvm.sh && nvm install --lts --no-progress >/dev/null && nvm alias default "lts/*" >/dev/null && node --version'
}

claude_code() {
  as_user 'curl -fsSL https://claude.ai/install.sh | bash >/dev/null && ~/.local/bin/claude --version'
}

nvim_config() {
  if [[ ! -d $H/.config/nvim ]]; then
    as_user 'git clone -q https://github.com/ali-valiev/nvim ~/.config/nvim' || return 1
  fi
  # Install the plugins at the lockfile versions now so the first start is quick (Treesitter/Mason finish on first start)
  as_user 'source /usr/share/nvm/init-nvm.sh; timeout 600 nvim --headless "+Lazy! restore" +qa >/dev/null 2>&1' || true
}

windows_launcher() {   # launcher entries "Windows" and "Stop Windows" (dotfiles/windows)
  local dir=$H/.local/share/applications
  install -d -o "$U" -g "$U" "$H/.local" "$H/.local/share" "$dir"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Windows' \
    'Comment=Windows 11 in a container (dockur/windows)' \
    "Exec=$H/.config/windows/windows.sh start" 'Terminal=false' > "$dir/windows.desktop"
  printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Stop Windows' \
    'Comment=Shut down the Windows container' \
    "Exec=$H/.config/windows/windows.sh stop" 'Terminal=false' > "$dir/windows-stop.desktop"
  chown "$U:$U" "$dir"/windows*.desktop
}

# AUR: yay is built once with makepkg; everything else from the AUR goes through yay.
# yay runs pacman through sudo, so the user gets passwordless sudo while this script runs only.
TMP_SUDO=/etc/sudoers.d/99-arch-setup-tmp
trap 'rm -f "$TMP_SUDO"' EXIT
aur_sudo() { echo "$U ALL=(ALL:ALL) NOPASSWD: ALL" > "$TMP_SUDO" && chmod 440 "$TMP_SUDO"; }

yay_install() {
  command -v yay >/dev/null && return 0
  local dir
  dir=$(as_user 'mktemp -d') || return 1
  as_user "git clone -q --depth 1 https://aur.archlinux.org/yay-bin.git $dir/yay-bin &&
           cd $dir/yay-bin && makepkg --noconfirm >/dev/null" || return 1
  pacman -U --noconfirm "$dir"/yay-bin/yay-bin-*.pkg.tar.zst >/dev/null || return 1
  rm -rf "$dir"
}

google_chrome() {   # updates come with "yay" like any other package
  command -v yay >/dev/null || return 1
  aur_sudo || return 1
  as_user 'yay -S --needed --noconfirm --answerclean None --answerdiff None --removemake google-chrome >/dev/null'
}

step "shell setup (prompt, aliases)"  shell_setup
step "Node LTS via nvm"                node_lts
step "Claude Code"                     claude_code
step "nvim config (ali-valiev/nvim)"   nvim_config
step "Windows launcher (dockur)"       windows_launcher
step "yay (AUR helper)"                yay_install
step "Google Chrome (yay)"             google_chrome

if ((${#FAILED[@]})); then
  printf 'user-apps: failed: %s\n' "${FAILED[*]}" >&2
  printf 'These failed during install (network?). Re-run: sudo bash ~/arch-setup/lib/user-apps.sh %s\n%s\n' \
    "$U" "$(printf -- '- %s\n' "${FAILED[@]}")" > "$H/INSTALL-TODO.txt"
  chown "$U:$U" "$H/INSTALL-TODO.txt"
  exit 1
fi
