# Installer UI: screens, step bar, prompts (gum) and the live install view.
# Pure bash + ANSI so it works before gum is installed; prompts use gum once it is.

# ---- look --------------------------------------------------------------------------------
if [[ -t 1 ]]; then
  C_ACC=$'\e[38;5;214m' C_OK=$'\e[38;5;108m' C_ERR=$'\e[38;5;167m' C_DIM=$'\e[38;5;244m'
  C_FG=$'\e[38;5;223m'  C_B=$'\e[1m' C_R=$'\e[0m'
else
  C_ACC= C_OK= C_ERR= C_DIM= C_FG= C_B= C_R=
fi
# The Linux text console (what the ISO shows on a laptop screen) lacks many Unicode glyphs: use plain ones there
if [[ ${TERM:-} == linux ]]; then
  G_OK="+" G_ERR="x" G_ON="►" G_OFF="○" G_CUR=">" G_ARROW="v" G_UP="^"; SPIN=('|' '/' '-' "\\")
  G_TL="┌" G_TR="┐" G_BL="└" G_BR="┘"
else
  G_OK="✔" G_ERR="✘" G_ON="●" G_OFF="○" G_CUR="▸" G_ARROW="↓" G_UP="↑"; SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  G_TL="╭" G_TR="╮" G_BL="╰" G_BR="╯"
fi
UI_DIR=/tmp/arch-setup-ui
LOG=${LOG:-/tmp/arch-setup.log}
STEPS=(Network Disk System Apps Review Install Finish)

# gum prompt colours (unknown variables are ignored by older gum versions)
export GUM_CHOOSE_CURSOR="$G_CUR " GUM_CHOOSE_CURSOR_FOREGROUND=214 GUM_CHOOSE_SELECTED_FOREGROUND=214
export GUM_CHOOSE_HEADER_FOREGROUND=244 GUM_CHOOSE_SELECTED_PREFIX="[x] " GUM_CHOOSE_UNSELECTED_PREFIX="[ ] "
export GUM_CHOOSE_CURSOR_PREFIX="[ ] "
export GUM_INPUT_PROMPT="> " GUM_INPUT_PROMPT_FOREGROUND=214 GUM_INPUT_CURSOR_FOREGROUND=214
export GUM_INPUT_HEADER_FOREGROUND=244 GUM_INPUT_WIDTH=60
export GUM_FILTER_INDICATOR_FOREGROUND=214 GUM_FILTER_MATCH_FOREGROUND=214 GUM_FILTER_HEADER_FOREGROUND=244
export GUM_FILTER_PROMPT="> " GUM_FILTER_PROMPT_FOREGROUND=214
export GUM_CHOOSE_PADDING='0 2' GUM_INPUT_PADDING='0 2' GUM_FILTER_PADDING='0 2' GUM_CONFIRM_PADDING='0 2'
export GUM_CONFIRM_PROMPT_FOREGROUND=223 GUM_CONFIRM_SELECTED_BACKGROUND=214 GUM_CONFIRM_SELECTED_FOREGROUND=0
export GUM_CONFIRM_UNSELECTED_BACKGROUND=238 GUM_CONFIRM_UNSELECTED_FOREGROUND=250

die()   { ui_cursor_on; printf '\n  %s%s %s%s\n\n' "$C_ERR" "$G_ERR" "$*" "$C_R" >&2; exit 1; }
info()  { printf '==> %s\n' "$*"; }      # goes to the log; the live view shows the latest one
cols()  { local c; c=$(tput cols 2>/dev/null) || c=80; echo "$(( c > 100 ? 100 : c ))"; }
ui_cursor_on()  { printf '\e[?25h'; }
ui_cursor_off() { printf '\e[?25l'; }

rule() { local n; n=$(cols); printf '%s%*s%s\n' "$C_DIM" "$((n - 2))" '' "$C_R" | sed 's/ /─/g; s/^/  /'; }

# ---- screens -----------------------------------------------------------------------------
# step_bar N: "✔ Network  ✔ Disk  ● System  ○ Apps ..." with step N highlighted
step_bar() {
  local i cur=$1 out="  "
  for i in "${!STEPS[@]}"; do
    if   (( i < cur )); then out+="${C_OK}${G_OK} ${STEPS[i]}${C_R}"
    elif (( i == cur )); then out+="${C_ACC}${C_B}${G_ON} ${STEPS[i]}${C_R}"
    else out+="${C_DIM}${G_OFF} ${STEPS[i]}${C_R}"; fi
    (( i < ${#STEPS[@]} - 1 )) && out+="${C_DIM}  ──  ${C_R}"
  done
  printf '%s\n' "$out"
}

# screen N "Title" ["one-line explanation"]: clear, banner, step bar, title
screen() {
  printf '\e[H\e[2J\e[3J'
  printf '\n  %s%sarch-setup%s %s· Arch Linux installer%s\n\n' "$C_ACC" "$C_B" "$C_R" "$C_DIM" "$C_R"
  step_bar "$1"
  printf '\n'; rule; printf '\n'
  printf '  %s%s%s\n' "$C_B$C_FG" "$2" "$C_R"
  [[ -n ${3:-} ]] && printf '  %s%s%s\n' "$C_DIM" "$3" "$C_R"
  printf '\n'
}
hint()     { printf '  %s%s%s\n' "$C_DIM" "$*" "$C_R"; }
warn()     { printf '  %s! %s%s\n' "$C_ACC" "$*" "$C_R"; }
bad()      { printf '  %s%s %s%s\n' "$C_ERR" "$G_ERR" "$*" "$C_R"; }
answered() { printf '  %s%s%s %s%-14s%s %s\n' "$C_OK" "$G_OK" "$C_R" "$C_DIM" "$1" "$C_R" "$2"; }

# box TEXT...: framed block (used for disk layout, review)
box() {
  local w=0 l
  for l in "$@"; do (( ${#l} > w )) && w=${#l}; done
  printf '  %s%s─%s─%s%s\n' "$C_DIM" "$G_TL" "$(printf '%*s' "$w" '' | sed 's/ /─/g')" "$G_TR" "$C_R"
  for l in "$@"; do printf '  %s│%s %-*s %s│%s\n' "$C_DIM" "$C_R" "$w" "$l" "$C_DIM" "$C_R"; done
  printf '  %s%s─%s─%s%s\n' "$C_DIM" "$G_BL" "$(printf '%*s' "$w" '' | sed 's/ /─/g')" "$G_BR" "$C_R"
}

# ---- prompts (gum) -----------------------------------------------------------------------
# A cancelled prompt (Esc / Ctrl+C) asks whether to quit instead of killing the installer.
quit_prompt() {
  if gum confirm "Quit the installer? Nothing has been changed on the disk."; then
    ui_cursor_on; printf '\n'; exit 0
  fi
}
# ask CMD...: run a gum command until it returns an answer
ask() {
  local out
  while true; do
    if out=$("$@") && [[ -n $out ]]; then printf '%s' "$out"; return 0; fi
    quit_prompt
  done
}
yesno()  { gum confirm --affirmative "Yes" --negative "No" "$1"; }
pick()   { local h=$1; shift; ask gum choose --header "$h" --height 12 "$@"; }
input()  { ask gum input --header "$1" --value "${2:-}"; }
# multi HEADER "label|label" ITEM...: checkbox list; returns the chosen items, one per line (may be empty)
multi()  { local h=$1 sel=$2; shift 2; gum choose --no-limit --height 14 --header "$h" --selected "$sel" "$@" || true; }

# new_secret VAR "label": ask twice, require a match
new_secret() {
  local -n _out=$1
  local a b
  while true; do
    a=$(ask gum input --password --header "$2")
    b=$(ask gum input --password --header "$2 (again)")
    [[ $a == "$b" ]] && break
    bad "Not matching, try again."
  done
  _out=$a
}

# ---- tasks before gum exists -------------------------------------------------------------
fmt_bytes() { awk -v b="$1" 'BEGIN { split("B KiB MiB GiB TiB", u); i = 1; while (b >= 1024 && i < 5) { b /= 1024; i++ }
                                     printf (i == 1 ? "%d %s" : "%.1f %s"), b, u[i] }'; }
fmt_time()  { printf '%d:%02d' $(( $1 / 60 )) $(( $1 % 60 )); }
rx_bytes()  { local f; for f in /sys/class/net/*/statistics/rx_bytes; do [[ $f == */lo/* ]] || cat "$f"; done 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'; }

# ui_run "message" CMD...: run quietly (output to the log) with a spinner, download speed and timer.
ui_run() {
  local msg=$1 pid rc=0 i=0 t0=$SECONDS r0 r1 speed=0
  shift
  ( trap - ERR; set +e; "$@" ) >>"$LOG" 2>&1 &
  pid=$!
  r0=$(rx_bytes); ui_cursor_off
  while kill -0 "$pid" 2>/dev/null; do
    if (( i % 4 == 0 )); then r1=$(rx_bytes); speed=$(( r1 - r0 )); r0=$r1; fi
    printf '\r\e[K  %s%s%s %s %s%s%s' "$C_ACC" "${SPIN[i++ % ${#SPIN[@]}]}" "$C_R" "$msg" "$C_DIM" \
      "$(fmt_time $((SECONDS - t0)))$( (( speed > 1024 )) && printf '   %s %s/s' "$G_ARROW" "$(fmt_bytes "$speed")")" "$C_R"
    sleep 0.25
  done
  wait "$pid" || rc=$?
  ui_cursor_on
  if (( rc == 0 )); then printf '\r\e[K  %s%s%s %s %s%s%s\n' "$C_OK" "$G_OK" "$C_R" "$msg" "$C_DIM" "$(fmt_time $((SECONDS - t0)))" "$C_R"
  else printf '\r\e[K  %s%s%s %s\n' "$C_ERR" "$G_ERR" "$C_R" "$msg"; tail -n 12 "$LOG" | sed 's/^/    /'; fi
  return $rc
}

ui_bootstrap() {
  screen 0 "Preparing the installer" "A few one-time steps so the rest of the install looks and works well."
  ui_run "Setting the clock"                 timedatectl set-ntp true || true
  # Wait for the ISO's keyring setup, otherwise signature checks can fail.
  ui_run "Starting the package keyring"      systemctl start pacman-init.service
  ui_run "Installing the prompt toolkit"     pacman -Sy --noconfirm --needed archlinux-keyring gum
  sleep 0.4
}

# ---- live install view -------------------------------------------------------------------
# Stages are announced with `stage KEY` (or a "##STAGE KEY" line in the log, e.g. from chroot.sh).
# The view runs in the background and only reads the log, so the install itself keeps normal
# shell semantics (globals, set -e). Download percentage comes from the pacman cache folder
# (UI_DIR/dl_total holds the bytes to fetch); speed comes from the network interface counters.
declare -A STAGE_LABEL=(
  [partition]="Partition the disk"          [encrypt]="Encrypt the disk (LUKS2)"
  [fs]="Create filesystems"                  [mirrors]="Pick the fastest mirrors"
  [packages]="Download and install packages" [configure]="Configure the system"
  [apps]="User apps (Chrome, Claude Code, nvim, ...)" [boot]="Install the bootloader"
)
STAGE_ORDER=(partition encrypt fs mirrors packages configure apps boot)
STAGES_ACTIVE=()

stage() { echo "##STAGE $1"; }

ui_live_start() {
  mkdir -p "$UI_DIR"
  STAGES_ACTIVE=()
  local s
  for s in "${STAGE_ORDER[@]}"; do [[ $s == encrypt ]] && (( ! ENCRYPT )) && continue; STAGES_ACTIVE+=("$s"); done
  printf '%s\n' "${STAGES_ACTIVE[@]}" > "$UI_DIR/stages"
  exec 3>&1 4>&2                      # fds 3/4: the real terminal; from here on the install itself only writes to the log
  ui_cursor_off
  ui_live "$(date +%s)" >&3 2>/dev/null &
  LIVE_PID=$!
  exec >>"$LOG" 2>&1
}

ui_live_stop() {
  [[ -n ${LIVE_PID:-} ]] || return 0
  kill "$LIVE_PID" 2>/dev/null; wait "$LIVE_PID" 2>/dev/null || true
  LIVE_PID=
  exec >&3 2>&4
  ui_cursor_on
}

bar() {  # bar PERCENT WIDTH
  local p=$1 w=$2 f
  (( p > 100 )) && p=100
  f=$(( p * w / 100 ))
  printf '%s%s%s%s%s' "$C_ACC" "$(printf '%*s' "$f" '' | sed 's/ /█/g')" "$C_DIM" "$(printf '%*s' "$((w - f))" '' | sed 's/ /░/g')" "$C_R"
}

ui_live() {
  local t_start=$1 cache=/mnt/var/cache/pacman/pkg
  trap - ERR; set +e
  local -a stages; mapfile -t stages < "$UI_DIR/stages"
  local -A began finished
  local cur="" last_rx now_rx speed=0 avg_speed=0 tick=0 w out s now pad
  last_rx=$(rx_bytes)
  local total base=0 got pct eta sub tailtxt k n m
  while true; do
    now=$(date +%s)
    # which stage are we in? the last marker in the log
    k=$(grep -a '^##STAGE ' "$LOG" 2>/dev/null | tail -n1 | cut -d' ' -f2)
    if [[ -n $k && $k != "$cur" ]]; then
      [[ -n $cur ]] && finished[$cur]=$now
      cur=$k; began[$k]=$now
    fi
    # network speed, smoothed over ~2 s
    now_rx=$(rx_bytes)
    speed=$(( (now_rx - last_rx) * 2 )); last_rx=$now_rx
    (( speed < 0 )) && speed=0
    avg_speed=$(( (avg_speed * 3 + speed) / 4 ))

    w=$(cols)
    out=""
    out+=$'\e[H'
    out+=$'\n'$(printf '  %s%sarch-setup%s %s· Arch Linux installer%s' "$C_ACC" "$C_B" "$C_R" "$C_DIM" "$C_R")$'\n\n'
    out+=$(step_bar 5)$'\n\n'
    pad=$(( w - 4 - 10 - 8 - 5 )); (( pad < 1 )) && pad=1
    out+=$(printf '  %sInstalling%s%*s%selapsed %s%s' "$C_B$C_FG" "$C_R" "$pad" '' "$C_DIM" "$(fmt_time $((now - t_start)))" "$C_R")$'\n'
    out+=$(rule)$'\n\n'
    for s in "${stages[@]}"; do
      if [[ -n ${finished[$s]:-} ]]; then
        out+=$(printf '  %s%s%s %-46s %s%s%s' "$C_OK" "$G_OK" "$C_R" "${STAGE_LABEL[$s]}" "$C_DIM" "$(fmt_time $((finished[$s] - began[$s])))" "$C_R")$'\n'
      elif [[ $s == "$cur" ]]; then
        out+=$(printf '  %s%s%s %s%-46s%s %s%s%s' "$C_ACC" "${SPIN[tick % ${#SPIN[@]}]}" "$C_R" "$C_B" "${STAGE_LABEL[$s]}" "$C_R" "$C_DIM" "$(fmt_time $((now - began[$s])))" "$C_R")$'\n'
        # detail line(s) for the running stage
        tailtxt=$(tail -n 60 "$LOG" 2>/dev/null | tr -d '\r' | grep -aE '[A-Za-z]{3}' | grep -av '^##STAGE' | tail -n 1 | cut -c1-$((w - 12)))
        if [[ $s == packages && -s $UI_DIR/dl_total ]]; then
          total=$(cat "$UI_DIR/dl_total")
          got=$(du -sb "$cache" 2>/dev/null | cut -f1); got=$(( ${got:-0} - $(cat "$UI_DIR/dl_base" 2>/dev/null || echo 0) ))
          (( got < 0 )) && got=0
          m=$(cat "$UI_DIR/pkg_total" 2>/dev/null || echo 0)
          n=$(sed -n '/^##STAGE packages/,$p' "$LOG" | grep -acE '^(installing|upgrading|reinstalling) ')
          (( n > 0 && m > 0 )) || n=""
          if [[ -n $n ]]; then
            (( n > m )) && n=$m
            pct=$(( n * 100 / m ))
            out+=$(printf '      %sInstalling%s  %s %3d%%   %s%d/%d packages%s' "$C_FG" "$C_R" "$(bar "$pct" 28)" "$pct" "$C_DIM" "$n" "$m" "$C_R")$'\n'
          else
            (( total > 0 )) && pct=$(( got * 100 / total )) || pct=0
            (( pct > 100 )) && pct=100
            eta=""
            (( avg_speed > 50000 && total > got && got > 0 )) && eta="   ETA $(fmt_time $(( (total - got) / avg_speed )))"
            out+=$(printf '      %sDownloading%s %s %3d%%   %s%s / %s   %s %s/s%s%s' "$C_FG" "$C_R" "$(bar "$pct" 28)" "$pct" "$C_DIM" \
                    "$(fmt_bytes "$got")" "$(fmt_bytes "$total")" "$G_ARROW" "$(fmt_bytes "$avg_speed")" "$eta" "$C_R")$'\n'
          fi
        elif (( avg_speed > 50000 )); then
          out+=$(printf '      %sdownloading  %s %s/s%s' "$C_DIM" "$G_ARROW" "$(fmt_bytes "$avg_speed")" "$C_R")$'\n'
        fi
        sub=$(tail -n 400 "$LOG" 2>/dev/null | grep -a '^==> ' | tail -n1 | cut -c5-$((w - 12)))
        [[ -n $sub && $s != packages ]] && out+=$(printf '      %s%s%s' "$C_FG" "$sub" "$C_R")$'\n'
        out+=$(printf '      %s%s%s' "$C_DIM" "$tailtxt" "$C_R")$'\n'
      else
        out+=$(printf '  %s%s %s%s' "$C_DIM" "$G_OFF" "${STAGE_LABEL[$s]}" "$C_R")$'\n'
      fi
    done
    out+=$'\n'
    out+=$(printf '  %sfull log: %s%s' "$C_DIM" "$LOG" "$C_R")$'\n'
    # one write, each line cleared to its end, then clear below: no flicker
    printf '%s' "$out" | sed 's/$/\x1b[K/' | head -c 20000
    printf '\e[J'
    (( tick++ ))
    sleep 0.5
  done
}

ui_failed() {   # ERR trap: stop the view, show what failed and the log tail
  local code=$1 line=$2 cmd=$3
  trap - ERR
  ui_live_stop
  printf '\n  %s%s The install stopped at: %s%s\n' "$C_ERR" "$G_ERR" "$cmd" "$C_R"
  printf '  %s(%s line %s, exit %s)%s\n\n' "$C_DIM" "${BASH_SOURCE[1]:-?}" "$line" "$code" "$C_R"
  hint "Last lines of the log:"
  tail -n 15 "$LOG" 2>/dev/null | sed 's/^/    /'
  printf '\n  %sFull log: %s%s\n\n' "$C_DIM" "$LOG" "$C_R"
  exit 1
}

ui_interrupted() { trap - ERR INT; ui_live_stop; printf '\n\n  %sInterrupted. The disk may be partly installed; run the installer again.%s\n\n' "$C_ERR" "$C_R"; exit 130; }
