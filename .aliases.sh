# Aliases
command -v eza &> /dev/null && alias ls='eza --color=auto' || alias ls='ls --color=auto'
alias ll='ls -l'
alias la='ls -a'
alias lla='ls -la'
command -v batcat &> /dev/null && alias bat='batcat'
command -v fdfind &> /dev/null && ! command -v fd &> /dev/null && alias fd='fdfind'
command -v bat &> /dev/null && alias cat='bat --style=plain --paging=never'
command -v bat &> /dev/null && alias less='bat --style=plain --paging=always'
alias mv='mv -iv'
alias cp='cp -riv'
alias grep='grep --color=auto'
if command -v paru &> /dev/null; then
    alias sys-upgrade='paru -Syu --repo && paru -Syu --aur --upgrademenu && paru -Su --aur --localrepo'
fi
if command -v apt &> /dev/null; then
    alias sys-upgrade='sudo apt update && sudo apt upgrade'
fi
if [ -n "$BASH_VERSION" ]; then
    alias sourcerc='source ~/.bashrc'
elif [ -n "$ZSH_VERSION" ]; then
    alias sourcerc='source ~/.zshrc'
fi
alias pgrep='pgrep -a'
alias pkill='pkill -e'
alias make='make -j$(nproc)'
alias gcam='git commit -am'
alias gs='git status'

# Get public IP address
alias ipv4='curl -4 ip.me'
alias ipv6='curl -6 ip.me'

# "Shortcuts" env vars
export STEAM_PREFIX_DIR="$HOME/.steam/steam/steamapps/compatdata/"
