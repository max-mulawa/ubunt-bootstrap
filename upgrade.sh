#!/bin/bash

GREEN='\033[0;32m'
NC='\033[0m' # No Color

pkg_installed() {
    dpkg -s "$1" >/dev/null 2>&1
}

echo -e "${GREEN}Updating apt package lists${NC}"
sudo apt update

if pkg_installed google-chrome-stable; then
    echo -e "${GREEN}Upgrading Chrome${NC}"
    sudo apt install --only-upgrade -y google-chrome-stable
else
    echo -e "${GREEN}Chrome is not installed${NC}"
fi

export PATH="/usr/local/go/bin:${HOME}/go/bin:${PATH}"

if [ -x "/usr/local/go/bin/go" ]; then
    goos=linux
    case "$(uname -m)" in
        x86_64) goarch=amd64 ;;
        aarch64|arm64) goarch=arm64 ;;
        *)
            echo "unsupported arch: $(uname -m)" >&2
            exit 1
            ;;
    esac

    latest=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1)
    current=$(go env GOVERSION 2>/dev/null || true)
    echo -e "${GREEN}Go current: ${current:-none}  latest: ${latest}${NC}"

    if [ "$current" != "$latest" ]; then
        echo -e "${GREEN}Upgrading Go to ${latest}${NC}"
        tmp=$(mktemp -d)
        trap 'rm -rf "$tmp"' EXIT
        file="${latest}.${goos}-${goarch}.tar.gz"
        expected=$(curl -fsSL 'https://go.dev/dl/?mode=json' \
            | jq -r --arg v "$latest" --arg f "$file" \
              '.[] | select(.version==$v) | .files[] | select(.filename==$f) | .sha256')
        curl -fsSL -o "$tmp/$file" "https://go.dev/dl/${file}"
        echo "${expected}  $tmp/$file" | sha256sum -c -
        sudo rm -rf /usr/local/go
        sudo tar -C /usr/local -xzf "$tmp/$file"
        hash -r
    else
        echo -e "${GREEN}Go already latest${NC}"
    fi
    go version

    if [ -x "${HOME}/go/bin/gopls" ]; then
        echo -e "${GREEN}Upgrading gopls${NC}"
        go install golang.org/x/tools/gopls@latest
        gopls version
    else
        echo -e "${GREEN}gopls is not installed${NC}"
    fi

    if [ -x "${HOME}/go/bin/dlv" ]; then
        echo -e "${GREEN}Upgrading Delve${NC}"
    else
        echo -e "${GREEN}Installing Delve${NC}"
    fi
    go install github.com/go-delve/delve/cmd/dlv@latest
    dlv version
else
    echo -e "${GREEN}Go is not installed${NC}"
fi

echo -e "${GREEN}Done${NC}"
