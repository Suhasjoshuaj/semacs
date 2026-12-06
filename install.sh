#!/usr/bin/env bash
# install.sh --- Everything semacs uses, on Linux, in one run.
#
#   ./install.sh                    install everything that is missing
#   ./install.sh --skip=rust,java   leave groups out
#   ./install.sh --config-only      only the Emacs side (packages, terminal
#                                   module, grammars); after a config change
#   ./install.sh --dry-run          show what would happen, change nothing
#
# Groups (all on by default): python go rust java cpp fonts extras
# Always: git, ripgrep, fd, a C compiler (tree-sitter grammars), Node.js
# and the servers that run on it (TS/JS, YAML, Bash, JSON, CSS, Dockerfile,
# TOML, prettier), then the Emacs packages, the terminal's native module
# and the grammars, ending with the doctor report.
#
# Safe to run again: whatever is present is skipped. System packages use
# sudo and the distro's package manager (apt, dnf or pacman). Everything
# else goes into your home (~/.local, ~/go, ~/.cargo) without sudo.
# Emacs 31.1+ itself is checked, not installed (no distro ships it yet
# everywhere; build it with tree-sitter and module support).

set -uo pipefail

CONFIG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKIP=","
DRY=0
CONFIG_ONLY=0
for arg in "$@"; do
  case "$arg" in
    --skip=*)      SKIP=",${arg#--skip=}," ;;
    --dry-run)     DRY=1 ;;
    --config-only) CONFIG_ONLY=1 ;;
    -h|--help)     sed -n '2,21p' "$0"; exit 0 ;;
    *)             echo "unknown option: $arg (see --help)"; exit 2 ;;
  esac
done

FAILED=()
say()  { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m  ! %s\033[0m\n' "$*"; }
want() { [[ "$SKIP" != *",$1,"* ]]; }
have() { command -v "$1" >/dev/null 2>&1; }

# step DESCRIPTION COMMAND...: run it, remember a failure, never abort.
step() {
  local what="$1"; shift
  if ((DRY)); then echo "  would: $what"; return 0; fi
  echo "  - $what"
  if ! "$@"; then warn "$what FAILED"; FAILED+=("$what"); return 1; fi
}

# Tools installed into the home directory must be found by this run too.
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$HOME/.local/go/bin:$HOME/go/bin:$HOME/.cargo/bin:$PATH"

case "$(uname -m)" in
  x86_64)        ARCH_GO=amd64 ARCH_NODE=x64 ;;
  aarch64|arm64) ARCH_GO=arm64 ARCH_NODE=arm64 ;;
  *)             ARCH_GO="" ARCH_NODE="" ;;
esac

# ============================================================
# SYSTEM PACKAGES
# ============================================================

if have apt-get; then PM=apt
elif have dnf; then PM=dnf
elif have pacman; then PM=pacman
else PM=""
fi

SUDO=""
if ((EUID != 0)); then
  if have sudo; then SUDO=sudo; else PM_NOSUDO=1; fi
fi

# Distro package name(s) for a tool.
pkgname() {
  case "$PM:$1" in
    apt:fd|dnf:fd)            echo fd-find ;;
    apt:cc)                   echo build-essential ;;
    dnf:cc)                   echo gcc gcc-c++ make ;;
    pacman:cc)                echo base-devel ;;
    apt:clangd)               echo clangd clang-format ;;
    dnf:clangd)               echo clang-tools-extra ;;
    pacman:clangd)            echo clang ;;
    apt:jdk)                  echo openjdk-21-jdk ;;
    dnf:jdk)                  echo java-21-openjdk-devel ;;
    pacman:jdk)               echo jdk21-openjdk ;;
    *:aspell)                 echo aspell aspell-en ;;
    pacman:pipx)              echo python-pipx ;;
    apt:python)               echo python3 python3-venv ;;
    dnf:python)               echo python3 ;;
    pacman:python)            echo python ;;
    apt:xz)                   echo xz-utils ;;
    *:rg)                     echo ripgrep ;;
    *:dot)                    echo graphviz ;;
    *:fc-cache)               echo fontconfig ;;
    *)                        echo "$1" ;;
  esac
}

pm_install() {
  case "$PM" in
    apt)    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -q "$@" >/dev/null ;;
    dnf)    $SUDO dnf install -y -q "$@" >/dev/null ;;
    pacman) $SUDO pacman -S --needed --noconfirm "$@" >/dev/null ;;
  esac
}

# system_packages TOOL...: install the distro packages of the TOOLs whose
# command is missing (TOOL is the command name, mapped by `pkgname').
system_packages() {
  local missing=() tool
  for tool in "$@"; do
    case "$tool" in
      fd)     have fd || have fdfind || missing+=(fd) ;;
      python) have python3 || missing+=(python) ;;
      jdk)    missing+=(jdk) ;;           # caller decided (version check)
      *)      have "$tool" || missing+=("$tool") ;;
    esac
  done
  ((${#missing[@]})) || return 0
  if [[ -z "$PM" || -n "${PM_NOSUDO:-}" ]]; then
    warn "install these yourself (no apt/dnf/pacman, or no sudo): ${missing[*]}"
    FAILED+=("system packages: ${missing[*]}")
    return 0
  fi
  local pkgs=()
  for tool in "${missing[@]}"; do
    read -r -a names <<<"$(pkgname "$tool")"
    pkgs+=("${names[@]}")
  done
  if [[ "$PM" == pacman ]]; then
    # Arch: one transaction, with the sync Arch requires (no partial upgrades).
    step "pacman: ${pkgs[*]}" $SUDO pacman -Syu --needed --noconfirm "${pkgs[@]}"
  else
    # One at a time: a name missing on an older release must not block the rest.
    local p
    for p in "${pkgs[@]}"; do step "$PM: $p" pm_install "$p"; done
  fi
}

version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

if ((! CONFIG_ONLY)); then

say "System packages ($PM${SUDO:+ via sudo})"
if [[ "$PM" == apt && $DRY -eq 0 && -z "${PM_NOSUDO:-}" ]]; then
  $SUDO apt-get update -q >/dev/null || warn "apt-get update failed"
fi
tools=(git rg fd cc curl unzip tar xz python fc-cache)
want python && tools+=(pipx)
want cpp    && tools+=(clangd)
want extras && tools+=(direnv aspell dot shfmt)
system_packages "${tools[@]}"

# ============================================================
# NODE.JS (language servers) -- 20+; official build if the distro's is old
# ============================================================

say "Node.js"
node_major() { node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0; }

install_node() {
  [[ -n "$ARCH_NODE" ]] || { echo "unsupported CPU $(uname -m)"; return 1; }
  local base="https://nodejs.org/dist/latest-v24.x" file
  file=$(curl -fsSL "$base/SHASUMS256.txt" | grep -o "node-v[0-9.]*-linux-$ARCH_NODE\.tar\.xz" | head -1) || return 1
  mkdir -p "$HOME/.local/opt" &&
    curl -fsSL "$base/$file" | tar -xJ -C "$HOME/.local/opt" &&
    ln -sfn "$HOME/.local/opt/${file%.tar.xz}" "$HOME/.local/opt/node" &&
    for b in node npm npx; do ln -sf "$HOME/.local/opt/node/bin/$b" "$HOME/.local/bin/$b"; done
}

if have node && (( $(node_major) >= 20 )); then
  echo "  node $(node --version) present"
else
  step "Node.js 24 LTS into ~/.local/opt/node" install_node
fi

# Global npm packages must not need sudo: use ~/.local unless the current
# prefix is already yours (nvm, fnm, volta keep their own).
npm_prefix_ok() {
  local prefix; prefix=$(npm prefix -g 2>/dev/null) || return 1
  [[ -w "$prefix" && "$prefix" != "$HOME/.local/opt/"* ]]
}
if have npm && ! npm_prefix_ok; then
  step "npm global prefix -> ~/.local" npm config set prefix "$HOME/.local"
fi

say "Language servers and formatters on Node"
npm_pkgs=()
need_npm() { have "$1" || npm_pkgs+=("$2"); }
need_npm typescript-language-server typescript-language-server
need_npm tsc                        typescript
need_npm yaml-language-server       yaml-language-server
need_npm bash-language-server       bash-language-server
need_npm vscode-json-language-server vscode-langservers-extracted
need_npm docker-langserver          dockerfile-language-server-nodejs
need_npm prettier                   prettier
need_npm tombi                      tombi
want python && need_npm pyright-langserver pyright
if ((${#npm_pkgs[@]})); then
  if have npm || ((DRY)); then
    step "npm -g: ${npm_pkgs[*]}" npm install -g --no-fund --no-audit --loglevel=error "${npm_pkgs[@]}"
  else
    warn "npm missing: skipped ${npm_pkgs[*]}"; FAILED+=("npm packages")
  fi
else
  echo "  all present"
fi

# ============================================================
# PYTHON
# ============================================================

if want python; then
  say "Python tools"
  if have black; then echo "  black present"
  elif have pipx || ((DRY)); then step "black (pipx)" pipx install black
  else warn "pipx missing: black not installed"; FAILED+=("black")
  fi
  echo "  (debugpy for SPC d: install it in each project's virtualenv)"
fi

# ============================================================
# GO -- 1.24+ (gopls needs it); official build if the distro's is old
# ============================================================

go_version() { go env GOVERSION 2>/dev/null | sed 's/^go//'; }

install_go() {
  [[ -n "$ARCH_GO" ]] || { echo "unsupported CPU $(uname -m)"; return 1; }
  local ver; ver=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1) || return 1
  rm -rf "$HOME/.local/go" &&
    curl -fsSL "https://go.dev/dl/$ver.linux-$ARCH_GO.tar.gz" | tar -xz -C "$HOME/.local"
}

if want go; then
  say "Go"
  if have go && version_ge "$(go_version)" 1.24; then
    echo "  go $(go_version) present"
  else
    step "Go into ~/.local/go" install_go
  fi
  have gopls || step "gopls" go install golang.org/x/tools/gopls@latest
  have dlv   || step "delve (debugger)" go install github.com/go-delve/delve/cmd/dlv@latest
fi
# shfmt from the distro when it has one, else from source.
if want extras && ! have shfmt && have go; then
  step "shfmt" go install mvdan.cc/sh/v3/cmd/shfmt@latest
fi

# ============================================================
# RUST
# ============================================================

if want rust; then
  say "Rust"
  if have rust-analyzer && have rustfmt; then
    echo "  rust-analyzer and rustfmt present"
  elif have rustup; then
    step "rust-analyzer + rustfmt" rustup component add rust-analyzer rustfmt
  else
    rustup_install() {
      curl -fsSL https://sh.rustup.rs |
        sh -s -- -y -q --no-modify-path --profile minimal -c rust-analyzer -c rustfmt
    }
    step "rustup + stable + rust-analyzer + rustfmt" rustup_install
  fi
fi

# ============================================================
# JAVA -- JDK 21+ and jdtls
# ============================================================

java_major() { java -version 2>&1 | sed -n 's/.*version "\([0-9]*\).*/\1/p' | head -1; }

install_jdtls() {
  local dir="$HOME/.local/share/jdtls"
  rm -rf "$dir" && mkdir -p "$dir" &&
    curl -fsSL https://download.eclipse.org/jdtls/snapshots/jdt-language-server-latest.tar.gz |
      tar -xz -C "$dir" &&
    ln -sf "$dir/bin/jdtls" "$HOME/.local/bin/jdtls"
}

if want java; then
  say "Java"
  jm=$(java_major)
  if (( ${jm:-0} >= 21 )); then
    echo "  java $jm present"
  else
    system_packages jdk
  fi
  have jdtls && echo "  jdtls present" || step "jdtls into ~/.local/share/jdtls" install_jdtls
fi

# ============================================================
# FONT -- Iosevka Nerd Font (settings.el)
# ============================================================

install_font() {
  local dir="$HOME/.local/share/fonts/IosevkaNerdFont"
  mkdir -p "$dir" &&
    curl -fsSL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Iosevka.tar.xz |
      tar -xJ -C "$dir" &&
    fc-cache -f "$dir" >/dev/null
}

if want fonts; then
  say "Font"
  if fc-list 2>/dev/null | grep -qi "Iosevka Nerd Font"; then
    echo "  Iosevka Nerd Font present"
  else
    step "Iosevka Nerd Font into ~/.local/share/fonts" install_font
  fi
fi

# ============================================================
# PATH -- make ~/.local/bin, Go and Cargo visible to login shells (and so
# to GUI Emacs, which imports PATH from one; its cache notices the change)
# ============================================================

say "PATH for login shells"
add_path_block() {
  local file="$1"
  grep -q '>>> semacs tools >>>' "$file" 2>/dev/null && return 0
  cat >>"$file" <<'EOF'

# >>> semacs tools >>>
for d in "$HOME/.cargo/bin" "$HOME/go/bin" "$HOME/.local/go/bin" "$HOME/.local/bin"; do
  case ":$PATH:" in *":$d:"*) ;; *) [ -d "$d" ] && PATH="$d:$PATH" ;; esac
done
export PATH
# <<< semacs tools <<<
EOF
  echo "  added to $file"
}
profiles=("$HOME/.profile")
[[ -f "$HOME/.bash_profile" ]] && profiles+=("$HOME/.bash_profile")
[[ -f "$HOME/.zprofile" || "${SHELL:-}" == */zsh ]] && profiles+=("$HOME/.zprofile")
for f in "${profiles[@]}"; do
  step "PATH block in $f" add_path_block "$f"
done

fi  # CONFIG_ONLY

# ============================================================
# EMACS -- packages, terminal module, grammars, health report
# ============================================================

say "Emacs"
EMACS="${EMACS:-emacs}"
emacs_version=$("$EMACS" --batch --eval '(princ emacs-version)' 2>/dev/null || true)
if [[ -z "$emacs_version" ]]; then
  warn "Emacs not found. Install Emacs 31.1+ (built with tree-sitter and"
  warn "dynamic modules), then run: $0 --config-only"
  FAILED+=("Emacs 31.1+")
elif ! version_ge "$emacs_version" 31.1; then
  warn "Emacs $emacs_version is too old (semacs needs 31.1+); then run: $0 --config-only"
  FAILED+=("Emacs 31.1+ (found $emacs_version)")
elif ((DRY)); then
  echo "  would: load the config once (packages, terminal module, grammars)"
else
  echo "  Emacs $emacs_version: installing packages, terminal module and grammars..."
  bootstrap=$(mktemp --suffix=.el)
  cat >"$bootstrap" <<'EOF'
;; -*- lexical-binding: t -*-
;; Written by install.sh: load the config once so every package, the
;; terminal's native module and the tree-sitter grammars get installed.
(load (expand-file-name "early-init.el" user-emacs-directory) nil t)
(load (expand-file-name "init.el" user-emacs-directory) nil t)
(message "semacs: packages %s"
         (if suhas--package-install-failed "INCOMPLETE (network or proxy?)" "installed"))
(condition-case err
    (when (require 'ghostel nil t)
      (let* ((dir (ghostel--module-directory))
             (module (expand-file-name (concat "ghostel-module" module-file-suffix) dir)))
        (if (file-exists-p module)
            (message "semacs: terminal native module present")
          (ghostel--download-module dir))))
  (error (message "semacs: terminal module not downloaded (%s); the first SPC t t offers it"
                  (error-message-string err))))
(suhas/treesit-install)
(princ (suhas/doctor--report))
(terpri)
EOF
  if ! "$EMACS" --batch --init-directory="$CONFIG_DIR" -l "$bootstrap"; then
    FAILED+=("Emacs bootstrap")
  fi
  rm -f "$bootstrap"
fi

# ============================================================
# SUMMARY
# ============================================================

say "Done"
if ((${#FAILED[@]})); then
  warn "Not completed:"
  for f in "${FAILED[@]}"; do warn "  $f"; done
  warn "Fix those, then run this script again (it skips what is already there)."
fi
echo "Log out and back in (or open a new login shell) so the PATH changes apply."
((${#FAILED[@]} == 0))
