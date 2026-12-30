#!/bin/bash

GREEN='\033[0;32m'
NC='\033[0m' # No Color

# Tools already installed by this script, init.sh, or a default Ubuntu desktop.
KNOWN_APT_PACKAGES=(
    apt-transport-https build-essential ca-certificates code containerd.io copyq curl
    direnv docker-buildx-plugin docker-ce docker-ce-cli docker-ce-rootless-extras
    docker-compose-plugin dropbox flameshot gh gimp git gnupg google-chrome-stable gpg
    htop iproute2 jq lsb-release net-tools ranger screenfetch terminator tree tshark
    unzip vim wget wireshark
    nodejs terraform
)
KNOWN_SNAP_PACKAGES=(
    yq vlc postman slack zoom-client astral-uv spotify
)
DEFAULT_SNAP_REGEX='^(bare|core|core[0-9]+|firefox|firmware-updater|gnome-.*|gtk-common-themes|kf6-.*|mesa-.*|snap-store|snapd|snapd-desktop-integration|thunderbird)$'
BASE_APT_REGEX='^(bsdutils|cryptsetup|dash|diffutils|efibootmgr|findutils|grep|grub-.*|gzip|hostname|hyphen-.*|ibus-.*|init|language-pack-.*|libchewing.*|libm17n-.*|libmarisa.*|libopencc.*|libotf.*|libpinyin.*|libreoffice-.*|linux-generic-.*|linux-modules-nvidia-.*|login|lvm2|m17n-db|mythes-.*|ncurses-.*|shim-signed|thunderbird-locale-.*|ubuntu-.*)$'
KNOWN_BINARIES=(
    aws aws_completer claude dlv docker-compose fzf gopls helm k9s kind kubectl
    kubectx kubens minikube ollama stern uv uvx zed
)

pkg_installed() {
    dpkg -s "$1" >/dev/null 2>&1
}

snap_installed() {
    snap list "$1" >/dev/null 2>&1
}

in_list() {
    local needle="$1"
    shift
    local item
    for item in "$@"; do
        if [ "$item" = "$needle" ]; then
            return 0
        fi
    done
    return 1
}

apt_origin() {
    apt-cache policy "$1" 2>/dev/null | awk '/\*\*\*/ {getline; print $2; exit}'
}

ensure_apt_packages() {
    local missing=()
    local pkg
    for pkg in "$@"; do
        if ! pkg_installed "$pkg"; then
            missing+=("$pkg")
        fi
    done
    if [ "${#missing[@]}" -eq 0 ]; then
        echo -e "${GREEN}Already installed: $*${NC}"
        return 0
    fi
    echo -e "${GREEN}Installing: ${missing[*]}${NC}"
    sudo apt install -y "${missing[@]}"
}

ensure_snap() {
    local snap_name="$1"
    shift
    if snap_installed "$snap_name"; then
        echo -e "${GREEN}${snap_name} already installed${NC}"
        return 0
    fi
    echo -e "${GREEN}Installing snap ${snap_name}${NC}"
    sudo snap install "$snap_name" "$@"
}

append_bashrc_once() {
    local line="$1"
    if ! grep -qF "$line" "$HOME/.bashrc"; then
        echo "$line" >> "$HOME/.bashrc"
    fi
}

ensure_code_extension() {
    local ext="$1"
    if code --list-extensions 2>/dev/null | grep -qx "$ext"; then
        echo -e "${GREEN}VS Code extension ${ext} already installed${NC}"
    else
        echo -e "${GREEN}Installing VS Code extension ${ext}${NC}"
        code --install-extension "$ext"
    fi
}

install_bash_completion() {
    local name="$1"
    shift
    "$@" completion bash | sudo tee "/usr/share/bash-completion/completions/${name}" > /dev/null
}

install_generated_completion() {
    local name="$1"
    shift
    if "$@" > "$WORKDIR/${name}.completion" 2>/dev/null && [ -s "$WORKDIR/${name}.completion" ]; then
        sudo install -m 0644 "$WORKDIR/${name}.completion" "/usr/share/bash-completion/completions/${name}"
        echo -e "${GREEN}Completion installed: ${name}${NC}"
    fi
}

install_complete_c_completion() {
    local name="$1"
    local completer="$2"
    if command -v "$name" >/dev/null 2>&1 && { [ -x "$completer" ] || command -v "$completer" >/dev/null 2>&1; }; then
        printf '# bash completion for %s\ncomplete -C %s %s\n' "$name" "$completer" "$name" \
            | sudo tee "/usr/share/bash-completion/completions/${name}" > /dev/null
        echo -e "${GREEN}Completion installed: ${name}${NC}"
    fi
}

configure_shell_completions() {
    echo -e "${GREEN}Configuring shell completions${NC}"

    install_complete_c_completion terraform "$(command -v terraform || true)"
    install_complete_c_completion aws "$(command -v aws_completer || true)"

    if command -v yq >/dev/null 2>&1; then
        install_generated_completion yq yq shell-completion bash
    fi
    if command -v npm >/dev/null 2>&1; then
        install_generated_completion npm npm completion
    fi
    if command -v uv >/dev/null 2>&1; then
        install_generated_completion uv uv generate-shell-completion bash
    fi
    if command -v uvx >/dev/null 2>&1; then
        install_generated_completion uvx uvx --generate-shell-completion bash
    fi
    if [ -x "$HOME/go/bin/stern" ]; then
        install_generated_completion stern "$HOME/go/bin/stern" --completion=bash
    elif command -v stern >/dev/null 2>&1; then
        install_generated_completion stern stern --completion=bash
    fi

    if [ -f /opt/kubectx/completion/kubectx.bash ]; then
        sudo install -m 0644 /opt/kubectx/completion/kubectx.bash /usr/share/bash-completion/completions/kubectx
        echo -e "${GREEN}Completion installed: kubectx${NC}"
    fi
    if [ -f /opt/kubectx/completion/kubens.bash ]; then
        sudo install -m 0644 /opt/kubectx/completion/kubens.bash /usr/share/bash-completion/completions/kubens
        echo -e "${GREEN}Completion installed: kubens${NC}"
    fi

    if [ -f "$HOME/.oh-my-bash/completions/go.completion.sh" ]; then
        sudo install -m 0644 "$HOME/.oh-my-bash/completions/go.completion.sh" /usr/share/bash-completion/completions/go
        echo -e "${GREEN}Completion installed: go${NC}"
    fi

    # direnv is loaded only under ~/src by bashrc/.bashrc_direnv
    if grep -qF 'eval "$(direnv hook bash)"' "$HOME/.bashrc"; then
        grep -vF 'eval "$(direnv hook bash)"' "$HOME/.bashrc" > "$WORKDIR/bashrc.nodirenv"
        cat "$WORKDIR/bashrc.nodirenv" > "$HOME/.bashrc"
    fi
}

latest_dropbox_version() {
    local arch version
    arch="$(dpkg --print-architecture)"
    version="$(curl -fsSL "https://linux.dropbox.com/ubuntu/dists/$(lsb_release -cs)/main/binary-${arch}/Packages" \
        | awk '/^Package: dropbox$/{found=1} found && /^Version:/{print $2; exit}')"
    if [ -z "$version" ]; then
        version="$(curl -fsSL "https://linux.dropbox.com/packages/ubuntu/" \
            | grep -oE "dropbox_[0-9.]+_${arch}\\.deb" \
            | sed -E "s/^dropbox_//; s/_${arch}\\.deb$//" \
            | sort -V \
            | tail -n 1)"
    fi
    printf '%s\n' "$version"
}

# oh-my-bash reads OSH_THEME before it is sourced. A later assignment has no effect.
ensure_osh_theme() {
    local theme="$1"
    local bashrc="$HOME/.bashrc"

    if [ ! -f "$bashrc" ]; then
        printf 'OSH_THEME="%s"\n' "$theme" >> "$bashrc"
        return 0
    fi

    if grep -qE '^[[:space:]]*OSH_THEME=' "$bashrc"; then
        sed -i -E "s|^[[:space:]]*OSH_THEME=.*$|OSH_THEME=\"${theme}\"|" "$bashrc"
    elif grep -q 'oh-my-bash.sh' "$bashrc"; then
        sed -i -E "/oh-my-bash\\.sh/i OSH_THEME=\"${theme}\"" "$bashrc"
    else
        printf 'OSH_THEME="%s"\n' "$theme" >> "$bashrc"
    fi
}

# Print custom apt packages, snaps, and binaries that this script does not install yet.
discover_extra_utilities() {
    local pkg origin snap_name bin_path bin_name
    local extra_apt=() extra_snap=() extra_bin=()

    echo -e "${GREEN}Discovering utilities not listed in install.sh${NC}"

    echo
    echo "Custom apt packages:"
    while IFS= read -r pkg; do
        [ -z "$pkg" ] && continue
        if in_list "$pkg" "${KNOWN_APT_PACKAGES[@]}"; then
            continue
        fi
        if [[ "$pkg" =~ $BASE_APT_REGEX ]]; then
            continue
        fi
        origin="$(apt_origin "$pkg")"
        extra_apt+=("$pkg")
        printf '  %-28s %s\n' "$pkg" "${origin:-unknown}"
    done < <(apt-mark showmanual | sort)

    if [ "${#extra_apt[@]}" -eq 0 ]; then
        echo "  (none)"
    fi

    echo
    echo "Custom snap packages:"
    while IFS= read -r snap_name; do
        [ -z "$snap_name" ] && continue
        if [[ "$snap_name" =~ $DEFAULT_SNAP_REGEX ]]; then
            continue
        fi
        if in_list "$snap_name" "${KNOWN_SNAP_PACKAGES[@]}"; then
            continue
        fi
        extra_snap+=("$snap_name")
        printf '  %s\n' "$snap_name"
    done < <(snap list 2>/dev/null | awk 'NR>1 {print $1}')

    if [ "${#extra_snap[@]}" -eq 0 ]; then
        echo "  (none)"
    fi

    echo
    echo "Regular binaries:"
    for bin_path in /usr/local/bin/* "$HOME/.local/bin/"* "$HOME/go/bin/"* "$HOME/.bun/bin/"*; do
        [ -e "$bin_path" ] || continue
        bin_name="$(basename "$bin_path")"
        if in_list "$bin_name" "${KNOWN_BINARIES[@]}"; then
            continue
        fi
        extra_bin+=("$bin_name")
        printf '  %-28s %s\n' "$bin_name" "$bin_path"
    done

    if [ "${#extra_bin[@]}" -eq 0 ]; then
        echo "  (none)"
    fi
}

if [ "${1:-}" = "--discover" ] || [ "${1:-}" = "discover" ]; then
    discover_extra_utilities
    exit 0
fi

unalias cp 2>/dev/null || true

WORKDIR="$(mktemp -d)"
# apt drops to _apt when installing a local .deb; that user must be able to read WORKDIR.
chmod 755 "$WORKDIR"

#https://askubuntu.com/questions/151819/how-do-i-swap-mouse-buttons-to-be-left-handed-from-the-terminal
if [ ! -f ~/.Xmodmap ]; then
    echo -e "${GREEN}Set right mouse button as primary${NC}"
    #temp change by folowing command
    xmodmap -e "pointer = 3 2 1"
    echo "pointer = 3 2 1" > ~/.Xmodmap
fi

echo "Updating package list and upgrading packages"
sudo apt update && sudo apt upgrade -y 

echo  -e "Installing tooling I enjoy"
ensure_apt_packages htop curl jq vim tree direnv unzip

ensure_snap yq

echo  -e "Installing networking tools"
ensure_apt_packages net-tools iproute2

if [ ! -d "$HOME/.oh-my-bash" ]; then
  echo  -e "${GREEN}Installing oh-my-bash${NC}"
  bash -c "$(curl -fsSL https://raw.githubusercontent.com/ohmybash/oh-my-bash/master/tools/install.sh)"
else
  echo -e "${GREEN}oh-my-bash already installed${NC}"
fi

# Set the theme after install: oh-my-bash writes a fresh ~/.bashrc.
if [ -f "$HOME/.oh-my-bash/themes/half-life/half-life.theme.sh" ]; then
  echo -e "${GREEN}Setting oh-my-bash theme to half-life${NC}"
  ensure_osh_theme "half-life"
else
  echo "half-life theme not found in ~/.oh-my-bash/themes" >&2
fi

rsync -a ./dotfiles/ "$HOME"

if pkg_installed code; then
    echo -e "${GREEN}VS Code already installed${NC}"
elif [ -f "/etc/apt/sources.list.d/vscode.list" ] || [ -f "/etc/apt/sources.list.d/vscode.sources" ]; then
    echo -e "${GREEN}Installing VS Code${NC}"
    sudo apt update
    sudo apt install code -yqq
else
    echo -e "${GREEN}Installing VS Code${NC}" #https://code.visualstudio.com/docs/setup/linux
    ensure_apt_packages wget gpg apt-transport-https
    wget -qO- https://packages.microsoft.com/keys/microsoft.asc | gpg --dearmor > "$WORKDIR/packages.microsoft.gpg"
    sudo install -o root -g root -m 644 "$WORKDIR/packages.microsoft.gpg" /etc/apt/trusted.gpg.d/
    sudo sh -c 'echo "deb [arch=amd64,arm64,armhf signed-by=/etc/apt/trusted.gpg.d/packages.microsoft.gpg] https://packages.microsoft.com/repos/code stable main" > /etc/apt/sources.list.d/vscode.list'
    sudo apt update
    sudo apt install code -yqq
    echo -e "${GREEN}VS Code installed${NC}"
fi
append_bashrc_once 'export PATH=$PATH:/usr/share/code/bin'

ensure_code_extension golang.go
ensure_code_extension anthropic.claude-code
ensure_code_extension dendron.dendron

if pkg_installed google-chrome-stable; then
    echo -e "${GREEN}Chrome already installed${NC}"
else
    echo -e "${GREEN}Installing chrome${NC}"
    #https://askubuntu.com/questions/423355/how-do-i-check-if-a-package-is-installed-on-my-server
    wget -O "$WORKDIR/google-chrome-stable_current_amd64.deb" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    chmod 644 "$WORKDIR/google-chrome-stable_current_amd64.deb"
    sudo apt install -y "$WORKDIR/google-chrome-stable_current_amd64.deb"
    echo -e "chrome installed"
fi

dropbox_version="$(latest_dropbox_version)"
if [ -z "$dropbox_version" ]; then
    echo "Could not determine the latest Dropbox version" >&2
    exit 1
fi
dropbox_deb="dropbox_${dropbox_version}_$(dpkg --print-architecture).deb"
if pkg_installed dropbox && [ "$(dpkg-query -W -f='${Version}' dropbox)" = "$dropbox_version" ]; then
    echo -e "${GREEN}Dropbox ${dropbox_version} already installed${NC}"
else
    echo -e "${GREEN}Installing Dropbox ${dropbox_version}${NC}"
    wget -O "$WORKDIR/$dropbox_deb" "https://linux.dropbox.com/packages/ubuntu/${dropbox_deb}"
    chmod 644 "$WORKDIR/$dropbox_deb"
    sudo apt install -y "$WORKDIR/$dropbox_deb"
    echo -e "Dropbox installed"
fi

#https://www.howtogeek.com/349844/how-to-stop-ubuntu-from-collecting-data-about-your-pc/
echo -e "turn off ubuntu data sending metrics"
ubuntu-report send no -f

# list of all themes >ls -d /usr/share/themes/*
echo -e "Set dark mode in desktop" #https://askubuntu.com/questions/769417/how-to-change-global-dark-theme-on-and-off-through-terminal
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'

echo -e "Chaging desktop background to gray" #https://askubuntu.com/questions/66914/how-to-change-desktop-background-from-command-line-in-unity
gsettings set org.gnome.desktop.background picture-uri-dark /usr/share/backgrounds/ubuntu-default-greyscale-wallpaper.png

echo -e "Dock launcher on the bottom" #https://linuxconfig.org/how-to-customize-dock-panel-on-ubuntu-20-04-focal-fossa-linux
gsettings set org.gnome.shell.extensions.dash-to-dock dock-position BOTTOM

echo -e "Installing gimp / flameshot (screenshots)"
ensure_apt_packages gimp flameshot

ensure_snap vlc

ensure_apt_packages ranger
append_bashrc_once 'alias r=". ranger"'

# CopyQ: install the package, then restore the saved config, commands, geometry, and autostart.
ensure_apt_packages copyq
mkdir -p "$HOME/.config/copyq" "$HOME/.config/autostart"
install_dir="$(pwd)"
cp -f "$install_dir/dotfiles/.config/copyq/copyq.conf" "$HOME/.config/copyq/copyq.conf"
cp -f "$install_dir/dotfiles/.config/copyq/copyq-commands.ini" "$HOME/.config/copyq/copyq-commands.ini"
cp -f "$install_dir/dotfiles/.config/copyq/copyq_geometry.ini" "$HOME/.config/copyq/copyq_geometry.ini"
cp -f "$install_dir/dotfiles/.config/autostart/copyq.desktop" "$HOME/.config/autostart/copyq.desktop"

#https://github.com/KittyKatt/screenFetch/wiki/Installation
ensure_apt_packages screenfetch

echo  -e "Installing Terminator"
ensure_apt_packages terminator
mkdir -p "$HOME/.config/terminator"
install_dir="$(pwd)"
cp -f "$install_dir/dotfiles/.config/terminator/config" "$HOME/.config/terminator/config"

ensure_snap postman
ensure_snap slack

# install networking capture tools
if pkg_installed wireshark && pkg_installed tshark; then
    echo -e "${GREEN}wireshark/tshark already installed${NC}"
else
    sudo DEBIAN_FRONTEND=noninteractive apt install -y wireshark tshark
fi

# Official Docker Engine packages: https://docs.docker.com/engine/install/ubuntu/
# Compose v2 is provided by docker-compose-plugin as `docker compose`.
DOCKER_PACKAGES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
docker_packages_missing=0
for pkg in "${DOCKER_PACKAGES[@]}"; do
    if ! pkg_installed "$pkg"; then
        docker_packages_missing=1
        break
    fi
done

if [ "$docker_packages_missing" -eq 0 ]; then
    echo -e "${GREEN}Docker already installed${NC}"
else
    echo  -e "${GREEN}Installing Docker Engine, Buildx, and Compose${NC}"
    ensure_apt_packages ca-certificates curl

    if [ ! -f /etc/apt/sources.list.d/docker.list ] && [ ! -f /etc/apt/sources.list.d/docker.sources ]; then
        sudo install -m 0755 -d /etc/apt/keyrings
        sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
        sudo chmod a+r /etc/apt/keyrings/docker.asc
        sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
        sudo apt-get update
    fi

    sudo apt-get install -y "${DOCKER_PACKAGES[@]}"
fi

if docker compose version >/dev/null 2>&1; then
    echo -e "${GREEN}Docker Compose plugin already available${NC}"
elif pkg_installed docker-compose-plugin; then
    echo -e "${GREEN}Docker Compose plugin installed${NC}"
else
    echo "Docker Compose plugin is missing" >&2
fi

if ! id -nG "$USER" | grep -qw docker; then
    sudo usermod -aG docker "$USER" #adding user to docker group https://askubuntu.com/questions/477551/how-can-i-use-docker-without-sudo
fi

#change ownership for local $HOME/.docker directory to docker group and user
if [ -d "$HOME/.docker" ]; then
    sudo chgrp -hR docker "$HOME/.docker" && sudo chown -R "$USER" "$HOME/.docker"
fi
if command -v docker >/dev/null 2>&1; then
    install_bash_completion docker docker
fi

if [ ! -x "/usr/local/bin/kubectl" ]; then
    echo  -e "${GREEN}Installing kubectl${NC}"
    #kubectl install https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/
    curl -L -o "$WORKDIR/kubectl" "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
    curl -L -o "$WORKDIR/kubectl.sha256" "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl.sha256"
    echo "$(cat "$WORKDIR/kubectl.sha256")  $WORKDIR/kubectl" | sha256sum --check
    sudo install -o root -g root -m 0755 "$WORKDIR/kubectl" /usr/local/bin/kubectl
else
    echo -e "${GREEN}kubectl already installed${NC}"
fi
append_bashrc_once 'export KUBECONFIG=$HOME/.kube/config'

if [ ! -x "/usr/local/bin/helm" ]; then
    echo  -e "${GREEN}Installing helm${NC}"
    helmVer=$(curl -SsL https://api.github.com/repos/helm/helm/releases/latest | jq -r .tag_name)
    wget -O "$WORKDIR/helm.tar.gz" "https://get.helm.sh/helm-${helmVer}-linux-amd64.tar.gz"
    tar -zxf "$WORKDIR/helm.tar.gz" -C "$WORKDIR"
    sudo install -m 0755 "$WORKDIR/linux-amd64/helm" /usr/local/bin/helm
else
    echo -e "${GREEN}helm already installed${NC}"
fi
if command -v helm >/dev/null 2>&1; then
    install_bash_completion helm helm
fi

#Install kubectx kubens fzf
if [ -x "/opt/kubectx/kubectx" ]; then
    echo  -e "${GREEN}kubectx/kubens already installed${NC}"
else
    echo  -e "${GREEN}Installing kubectx/kubens/fzf${NC}"
    #https://github.com/ahmetb/kubectx#manual-installation-macos-and-linux
    sudo git clone https://github.com/ahmetb/kubectx /opt/kubectx
fi
sudo ln -sfn /opt/kubectx/kubectx /usr/local/bin/kubectx
sudo ln -sfn /opt/kubectx/kubens /usr/local/bin/kubens

if [ -d "$HOME/.fzf" ]; then
    echo -e "${GREEN}fzf already installed${NC}"
else
    #https://github.com/junegunn/fzf
    git clone --depth 1 https://github.com/junegunn/fzf.git ~/.fzf
    ~/.fzf/install --all
fi

if [ ! -x "/usr/local/bin/minikube" ]; then
    echo  -e "${GREEN}Installing minikube${NC}"
    curl -L -o "$WORKDIR/minikube-linux-amd64" https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64
    sudo install -m 0755 "$WORKDIR/minikube-linux-amd64" /usr/local/bin/minikube
else
    echo -e "${GREEN}minikube already installed${NC}"
fi
if command -v minikube >/dev/null 2>&1; then
    install_bash_completion minikube minikube
fi

if [ ! -x "/usr/local/bin/kind" ]; then
    echo  -e "${GREEN}Installing kind${NC}"
    kindVersion=$(curl -SsL https://api.github.com/repos/kubernetes-sigs/kind/releases/latest | jq -r .tag_name)
    wget -O "$WORKDIR/kind-linux-amd64" "https://github.com/kubernetes-sigs/kind/releases/download/${kindVersion}/kind-linux-amd64"
    sudo install -m 0755 "$WORKDIR/kind-linux-amd64" /usr/local/bin/kind
else
    echo -e "${GREEN}kind already installed${NC}"
fi
if command -v kind >/dev/null 2>&1; then
    install_bash_completion kind kind
fi

if [ ! -x "/usr/local/bin/k9s" ]; then
    echo  -e "${GREEN}Installing k9s${NC}"
    k9sVersion=$(curl -SsL https://api.github.com/repos/derailed/k9s/releases/latest | jq -r .tag_name)
    wget -O "$WORKDIR/k9s_Linux_amd64.tar.gz" "https://github.com/derailed/k9s/releases/download/${k9sVersion}/k9s_Linux_amd64.tar.gz"
    tar -zxf "$WORKDIR/k9s_Linux_amd64.tar.gz" -C "$WORKDIR"
    sudo install -m 0755 "$WORKDIR/k9s" /usr/local/bin/k9s
else
    echo -e "${GREEN}k9s already installed${NC}"
fi
if command -v k9s >/dev/null 2>&1; then
    install_bash_completion k9s k9s
fi

if [ -x "/usr/local/go/bin/go" ]; then
    echo -e "${GREEN}Go already installed${NC}"
else
    echo  -e "${GREEN}Installing Go${NC}"
    curl -L -o "$WORKDIR/go.linux-amd64.tar.gz" "https://go.dev/dl/$(curl -fsSL 'https://go.dev/dl/?mode=json' | jq -r '.[0].version').linux-amd64.tar.gz"
    sudo rm -rf /usr/local/go
    sudo tar -C /usr/local -xzf "$WORKDIR/go.linux-amd64.tar.gz"
    /usr/local/go/bin/go version
fi
append_bashrc_once 'export PATH=$PATH:/usr/local/go/bin:$HOME/go/bin'
export PATH="$PATH:/usr/local/go/bin:$HOME/go/bin"

# k8s logs watcher
if [ -x "$HOME/go/bin/stern" ]; then
    echo -e "${GREEN}stern already installed${NC}"
else
    echo -e "${GREEN}Installing stern${NC}"
    go install github.com/stern/stern@latest
fi

ensure_snap zoom-client

if pkg_installed terraform; then
    echo -e "${GREEN}Terraform already installed${NC}"
else
    echo -e "${GREEN}Installing Terraform${NC}"
    if [ ! -f /usr/share/keyrings/hashicorp-archive-keyring.gpg ]; then
        wget -O- https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
    fi
    if [ ! -f "/etc/apt/sources.list.d/hashicorp.list" ]; then
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list > /dev/null
        sudo apt update
    fi
    sudo apt install -y terraform
fi

if pkg_installed nodejs && apt-cache policy nodejs | grep -q nodesource; then
    echo -e "${GREEN}Node.js already installed${NC}"
else
    echo -e "${GREEN}Installing Node.js 26 from NodeSource${NC}"
    ensure_apt_packages ca-certificates curl gnupg
    if [ ! -f /usr/share/keyrings/nodesource.gpg ]; then
        curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key | gpg --dearmor | sudo tee /usr/share/keyrings/nodesource.gpg > /dev/null
        sudo chmod 644 /usr/share/keyrings/nodesource.gpg
    fi
    if [ ! -f "/etc/apt/sources.list.d/nodesource.sources" ]; then
        sudo tee /etc/apt/sources.list.d/nodesource.sources > /dev/null <<EOF
Types: deb
URIs: https://deb.nodesource.com/node_26.x
Suites: nodistro
Components: main
Architectures: $(dpkg --print-architecture)
Signed-By: /usr/share/keyrings/nodesource.gpg
EOF
    fi
    if [ ! -f /etc/apt/preferences.d/nodejs ]; then
        echo "Package: nodejs" | sudo tee /etc/apt/preferences.d/nodejs > /dev/null
        echo "Pin: origin deb.nodesource.com" | sudo tee -a /etc/apt/preferences.d/nodejs > /dev/null
        echo "Pin-Priority: 600" | sudo tee -a /etc/apt/preferences.d/nodejs > /dev/null
    fi
    sudo apt update
    sudo apt install -y nodejs
fi

if pkg_installed gh && [ -f "/etc/apt/sources.list.d/github-cli.list" ]; then
    echo -e "${GREEN}GitHub CLI already installed${NC}"
else
    echo -e "${GREEN}Installing GitHub CLI${NC}"
    sudo mkdir -p -m 755 /etc/apt/keyrings
    if [ ! -f /etc/apt/keyrings/githubcli-archive-keyring.gpg ]; then
        wget -nv -O- https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo tee /etc/apt/keyrings/githubcli-archive-keyring.gpg > /dev/null
        sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
    fi
    if [ ! -f "/etc/apt/sources.list.d/github-cli.list" ]; then
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null
        sudo apt update
    fi
    sudo apt install -y gh
fi

# --- discovered custom snap packages ---
ensure_snap astral-uv --classic
ensure_snap spotify

# --- discovered regular binaries ---
if [ -x "/usr/local/bin/aws" ]; then
    echo -e "${GREEN}AWS CLI already installed${NC}"
else
    echo -e "${GREEN}Installing AWS CLI v2${NC}"
    curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "$WORKDIR/awscliv2.zip"
    unzip -q "$WORKDIR/awscliv2.zip" -d "$WORKDIR"
    sudo "$WORKDIR/aws/install"
fi

if [ -x "/usr/local/bin/ollama" ]; then
    echo -e "${GREEN}Ollama already installed${NC}"
else
    echo -e "${GREEN}Installing Ollama${NC}"
    curl -fsSL https://ollama.com/install.sh | sh
fi

if [ -x "$HOME/.local/bin/claude" ]; then
    echo -e "${GREEN}Claude Code already installed${NC}"
else
    echo -e "${GREEN}Installing Claude Code${NC}"
    curl -fsSL https://claude.ai/install.sh | bash
fi

if [ -x "$HOME/.local/bin/zed" ]; then
    echo -e "${GREEN}Zed already installed${NC}"
else
    echo -e "${GREEN}Installing Zed${NC}"
    curl -f https://zed.dev/install.sh | sh
fi
append_bashrc_once 'export PATH="$HOME/.local/bin:$PATH"'

if [ -x "$HOME/go/bin/gopls" ]; then
    echo -e "${GREEN}gopls already installed${NC}"
else
    echo -e "${GREEN}Installing gopls${NC}"
    go install golang.org/x/tools/gopls@latest
fi

if [ -x "$HOME/go/bin/dlv" ]; then
    echo -e "${GREEN}Delve already installed${NC}"
else
    echo -e "${GREEN}Installing Delve${NC}"
    go install github.com/go-delve/delve/cmd/dlv@latest
fi

configure_shell_completions

install_dir=$(pwd)
if ! grep -qF "#.bashrc extensions" ~/.bashrc; then
    echo  -e "${GREEN}Installing bashrc extensions${NC}"
    echo "#.bashrc extensions" >> ~/.bashrc
fi
for bashrc_file in "$install_dir"/bashrc/.bashrc* ; do
    append_bashrc_once "source ${bashrc_file}"
done

discover_extra_utilities

echo -e "${GREEN}Done${NC}"
