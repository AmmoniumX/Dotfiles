#!/bin/bash
set -euo pipefail

_root_dir="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
DRY_RUN=false
BACKUP_DIR="${_root_dir}/.backups/$(date +%Y-%m-%d_%H-%M-%S)"
FORCED_CONFIRM=-1 # -1: not set, 0: always no, 1: always yes
EARLY_SUDO=false # if set, sudo is run at the start to cache credentials
CONFIRMATION_STACK="" # set from args to force yes/no for a sequence of arguments, e.g "nnyn"

usage() {
    echo "Usage: $0 [-d] [--yes-all | --no-all] [--ask-sudo] [STACK]"
    echo "  -d, --dry-run: Dry run - print what would be done without actually making changes."
    echo "  --yes-all:     Answer yes to every confirmation prompt."
    echo "  --no-all:      Answer no to every confirmation prompt."
    echo "  --ask-sudo:    Run 'sudo -v' at the start to cache credentials."
    echo "  STACK:         Answers for the confirmation prompts in order, one character"
    echo "                 per prompt (e.g. 'nnyn'). Remaining prompts are asked interactively."
    echo "                 Cannot be combined with --yes-all or --no-all."
    exit 1
}

while [ $# -gt 0 ]; do
    case "$1" in
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        --yes-all)
            FORCED_CONFIRM=1
            shift
            ;;
        --no-all)
            FORCED_CONFIRM=0
            shift
            ;;
        --ask-sudo)
            EARLY_SUDO=true
            shift
            ;;
        -*)
            usage
            exit 1
            ;;
        *)
            if [ -n "$CONFIRMATION_STACK" ]; then
                echo "Error: Multiple confirmation stacks provided." >&2
                usage
                exit 1
            fi
            CONFIRMATION_STACK="$1"
            shift
            ;;
    esac
done

if [[ -n "$CONFIRMATION_STACK" && "$FORCED_CONFIRM" -ne -1 ]]; then
    echo "Error: Cannot use both confirmation stack and yes-all/no-all." >&2
    usage
    exit 1
fi

if $EARLY_SUDO; then
    sudo -v
fi

## =============================================================================
## Function: ask_confirm
## Description:
##   Asks the user for confirmation with a prompt, then reads input.
##   Returns true if inputs matches 'y' or 'Y', and false otherwise.
##   If FORCED_CONFIRM is set to 0 or 1, it will return that without reading
##   If CONFIRMATION_STACK is not empty, it will read the next character from it and return that as the response.
##   Always prints the prompt, even if not reading from input
## Parameters:
##   $1 - The prompt message to display
## Returns:
##   0 if confirmed, 1 if not confirmed
## =============================================================================
ask_confirm() {
    echo -n "$1 [y/N]: "

    # Check FORCED_CONFIRM
    if (( FORCED_CONFIRM == 1 )); then
        echo
        return 0
    elif (( FORCED_CONFIRM == 0 )); then
        echo
        return 1
    fi

    local response from_input=false
    # Check CONFIRMATION_STACK
    if [[ -n "$CONFIRMATION_STACK" ]]; then
        response="${CONFIRMATION_STACK:0:1}"
        CONFIRMATION_STACK="${CONFIRMATION_STACK:1}"
    else
        read -r response
        from_input=true
    fi

    # print the response unless it was typed into a terminal
    if ! $from_input || ! [ -t 0 ]; then
        echo "$response"
    fi

    [[ "$response" =~ ^[Yy]$ ]]
}

if ! command -v stow >/dev/null 2>&1; then
    echo "Error: GNU Stow is required but not installed (e.g. 'sudo pacman -S stow' or 'sudo apt install stow')." >&2
    exit 1
fi

# Colors
COLOR_RESET=$(tput sgr0)
COLOR_YELLOW=$(tput setaf 3)
COLOR_CYAN=$(tput setaf 6)

cd "$_root_dir"

# Stow's command-line --ignore matches path suffixes, not package-anchored paths.
STOW_ARGS=(--no-folding -t "$HOME")
if ! ask_confirm "Do you want to include the biri (niri fork) configs?"; then
    STOW_ARGS+=(--ignore='/biri' --ignore='/biri\.config\.kdl' --ignore='/biri\.service\.d')
fi

# Ask stow what it would do first. Anything it would refuse to overwrite -
# a real file/dir in the way, or a foreign symlink stow doesn't recognize
# as its own (e.g. one left by the old install.sh) - gets moved into a
# timestamped backup so the real run can proceed without prompts.
conflicts=()
while IFS= read -r rel; do
    conflicts+=("$rel")
done < <(stow -n -v "${STOW_ARGS[@]}" . 2>&1 | grep -oP '(?:over existing target \K[^ ]+(?= since neither a link nor a directory)|existing target is not owned by stow: \K.+)' || true)

if [ "${#conflicts[@]}" -gt 0 ]; then
    for rel in "${conflicts[@]}"; do
        target_path="$HOME/$rel"
        echo "${COLOR_YELLOW}BACKUP:${COLOR_RESET} $target_path -> $BACKUP_DIR/$rel"
        if ! $DRY_RUN; then
            backup_dest="$BACKUP_DIR/$rel"
            mkdir -p "$(dirname "$backup_dest")"
            mv "$target_path" "$backup_dest" || { echo "Error: Failed to back up $target_path" >&2; exit 1; }
        fi
    done
fi

if $DRY_RUN; then
    echo "This was a dry run. No changes were made."
    exit 0
fi

echo "${COLOR_CYAN}Running stow...${COLOR_RESET}"
stow -v "${STOW_ARGS[@]}" .

# Overrides the PAM service packaged with Plasma Login Manager so logging in unlocks the oo7 keyring.
PLM_PAM_SRC="$_root_dir/ignore/pam.d/plasmalogin"
PLM_PAM_DST="/etc/pam.d/plasmalogin"

if ask_confirm "Do you want to deploy the Plasma Login Manager PAM config to ${PLM_PAM_DST}? (requires sudo)" && [ -f "$PLM_PAM_SRC" ]; then
    if ! command -v plasmalogin >/dev/null 2>&1; then
        echo "${COLOR_YELLOW}Skipped:${COLOR_RESET} plasma-login-manager is not installed (e.g. 'sudo pacman -S plasma-login-manager')."
    elif ! [ -f /etc/pam.d/system-login ]; then
        echo "${COLOR_YELLOW}Skipped:${COLOR_RESET} /etc/pam.d/system-login does not exist on this distro."
    else
        echo "${COLOR_CYAN}Installing ${PLM_PAM_DST}...${COLOR_RESET}"
        if [ -e "$PLM_PAM_DST" ] && ! /usr/bin/cmp -s "$PLM_PAM_SRC" "$PLM_PAM_DST"; then
            backup_dest="$BACKUP_DIR/etc/pam.d/$(basename "$PLM_PAM_DST")"
            echo "${COLOR_YELLOW}BACKUP:${COLOR_RESET} $PLM_PAM_DST -> $backup_dest"
            mkdir -p "$(dirname "$backup_dest")"
            /usr/bin/cp -p "$PLM_PAM_DST" "$backup_dest"
        fi
        sudo /usr/bin/install -D -m 644 -o root -g root "$PLM_PAM_SRC" "$PLM_PAM_DST"
        if ! systemctl is-enabled --quiet plasmalogin.service; then
            echo "To make it the login manager: sudo systemctl enable --force plasmalogin.service"
        fi
    fi
fi

# Arch's default polkit rule only treats "wheel" as admin, so this adds
# "sudo" too, letting polkit agents ask for the user's password instead of
# root's.
POLKIT_RULE="/etc/polkit-1/rules.d/49-sudo-group.rules"

if ask_confirm "Do you want to add a polkit rule so wheel and sudo members can authenticate? (requires sudo)"; then
    echo "${COLOR_CYAN}Writing ${POLKIT_RULE}...${COLOR_RESET}"
    sudo tee "$POLKIT_RULE" >/dev/null <<'EOF'
polkit.addAdminRule(function(action, subject) {
    return ["unix-group:wheel", "unix-group:sudo"];
});
EOF
fi

# NetworkManager only runs dispatcher scripts that are root-owned, executable
# and not writable by group/others, so this is installed with explicit modes.
NM_DISPATCHER_SRC="$_root_dir/ignore/NetworkManager/dispatcher.d/99-wifi-ethernet.sh"
NM_DISPATCHER_DST="/etc/NetworkManager/dispatcher.d/99-wifi-ethernet.sh"
NM_RESUME_SRC="$_root_dir/ignore/systemd/system/wifi-ethernet-resume.service"
NM_RESUME_DST="/etc/systemd/system/wifi-ethernet-resume.service"

if ask_confirm "Do you want to install the NetworkManager dispatcher that disables Wi-Fi while ethernet is up? (requires sudo)" && [ -f "$NM_DISPATCHER_SRC" ]; then
    echo "${COLOR_CYAN}Installing ${NM_DISPATCHER_DST}...${COLOR_RESET}"
    if [ -e "$NM_DISPATCHER_DST" ] && ! /usr/bin/cmp -s "$NM_DISPATCHER_SRC" "$NM_DISPATCHER_DST"; then
        backup_dest="$BACKUP_DIR/etc/NetworkManager/dispatcher.d/$(basename "$NM_DISPATCHER_DST")"
        echo "${COLOR_YELLOW}BACKUP:${COLOR_RESET} $NM_DISPATCHER_DST -> $backup_dest"
        mkdir -p "$(dirname "$backup_dest")"
        /usr/bin/cp -p "$NM_DISPATCHER_DST" "$backup_dest"
    fi
    sudo /usr/bin/install -D -m 755 -o root -g root "$NM_DISPATCHER_SRC" "$NM_DISPATCHER_DST"
    sudo /usr/bin/install -D -m 644 -o root -g root "$NM_RESUME_SRC" "$NM_RESUME_DST"
    sudo systemctl daemon-reload
    sudo systemctl enable "$(basename "$NM_RESUME_DST")"
fi

if ask_confirm "Do you want to configure git globals for delta pager?"; then
    set -x
    git config --global core.pager delta
    git config --global interactive.diffFilter 'delta --color-only'
    git config --global delta.navigate true
    git config --global delta.dark true
    git config --global delta.line-numbers true
    git config --global delta.line-numbers-left-format ''
    git config --global delta.keep-plus-minus-markers true
    git config --global delta.file-decoration-style 'gray ol ul'
    git config --global delta.hunk-header-decoration-style 'omit'
    git config --global merge.conflictStyle zdiff3
    { set +x; } 2>/dev/null
else
    echo "Skipped."
fi

GLOBAL_SHORTCUTS_SRC="$_root_dir/.config/quickshell/global-shortcuts"
GLOBAL_SHORTCUTS_BIN="$HOME/.local/bin/qs-global-shortcuts"

if ask_confirm "Do you want to build and install the quickshell global shortcuts prompt daemon? (requires go)"; then
    if ! command -v go >/dev/null 2>&1; then
        echo "${COLOR_YELLOW}Skipped:${COLOR_RESET} go is not installed (e.g. 'sudo pacman -S go')."
    else
        echo "${COLOR_CYAN}Building ${GLOBAL_SHORTCUTS_BIN}...${COLOR_RESET}"
        GLOBAL_SHORTCUTS_BUILD="$(mktemp -d)"
        (cd "$GLOBAL_SHORTCUTS_SRC" && go build -trimpath -o "$GLOBAL_SHORTCUTS_BUILD/qs-global-shortcuts" .)
        # install replaces the file instead of writing into it, so a running daemon does not fail with ETXTBSY.
        /usr/bin/install -D -m 755 "$GLOBAL_SHORTCUTS_BUILD/qs-global-shortcuts" "$GLOBAL_SHORTCUTS_BIN"
        rm -rf "$GLOBAL_SHORTCUTS_BUILD"
        echo "Restart quickshell to pick up a rebuilt daemon."
    fi
fi

# Packages built into this repo with 'paru -S --aur --localrepo' take priority over the other repos.
AUR_REPO_NAME="aur-local"
AUR_REPO_DIR="/var/lib/repo/$AUR_REPO_NAME"

if ask_confirm "Do you want to add a local pacman repo for AUR packages that override other repos? (requires sudo, edits /etc/pacman.conf)"; then
    if ! command -v repo-add >/dev/null 2>&1; then
        echo "${COLOR_YELLOW}Skipped:${COLOR_RESET} pacman is not installed."
    else
        echo "${COLOR_CYAN}Creating ${AUR_REPO_DIR}...${COLOR_RESET}"
        sudo /usr/bin/install -d -m 755 -o "$(id -u)" -g "$(id -g)" "$AUR_REPO_DIR"
        # repo-add does not create a database without packages
        if ! [ -e "$AUR_REPO_DIR/$AUR_REPO_NAME.db" ]; then
            for ext in db files; do
                bsdtar -czf "$AUR_REPO_DIR/$AUR_REPO_NAME.$ext.tar.gz" -T /dev/null
                ln -sf "$AUR_REPO_NAME.$ext.tar.gz" "$AUR_REPO_DIR/$AUR_REPO_NAME.$ext"
            done
        fi
        if ! pacman-conf --repo-list | /usr/bin/grep -qx "$AUR_REPO_NAME"; then
            backup_dest="$BACKUP_DIR/etc/pacman.conf"
            echo "${COLOR_YELLOW}BACKUP:${COLOR_RESET} /etc/pacman.conf -> $backup_dest"
            mkdir -p "$(dirname "$backup_dest")"
            /usr/bin/cp -p /etc/pacman.conf "$backup_dest"
            awk -v name="$AUR_REPO_NAME" -v dir="$AUR_REPO_DIR" '
                /^\[/ && !/^\[options\]/ && !added {
                    printf "[%s]\nSigLevel = PackageOptional DatabaseOptional\nServer = file://%s\n\n", name, dir
                    added = 1
                }
                { print }
            ' "$backup_dest" | sudo tee /etc/pacman.conf >/dev/null
        fi
        echo "To add a package: paru -S --aur --localrepo <package>"
    fi
fi

echo "Installation complete."
