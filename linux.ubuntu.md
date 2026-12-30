---
id: fxpd2un3ezhqxt6o84tqrgs
title: Ubuntu
desc: ''
updated: 1696081247738
created: 1667493670048
---

# Create ISO 

```shell
wget https://releases.ubuntu.com/resolute/ubuntu-26.04-desktop-amd64.iso
sudo dd bs=4M if=./ubuntu-26.04-desktop-amd64.iso of=/dev/sdb conv=fdatasync status=progress

wget https://releases.ubuntu.com/noble/ubuntu-24.04.1-desktop-amd64.iso
wget https://releases.ubuntu.com/noble/SHA256SUMS
wget https://releases.ubuntu.com/noble/SHA256SUMS.gpg

sudo dd bs=4M if=./ubuntu-24.04.1-desktop-amd64.iso of=/dev/sdb conv=fdatasync status=progress


wget https://releases.ubuntu.com/jammy/ubuntu-22.04.5-desktop-amd64.iso
sudo dd bs=4M if=./ubuntu-22.04.5-desktop-amd64.iso of=/dev/sdb conv=fdatasync status=progress


sha256sum -c SHA256SUMS 2>&1 | grep OK

```

# make monitor dual display work

Lenove P50

During installation I've changed to install also 3rd party software! So by default I had `nvidia-driver-535` installed as the default.


## diagnostics
```bash
ubuntu-drivers devices

....
vendor   : NVIDIA Corporation
model    : GM107GLM [Quadro M1000M]
driver   : nvidia-driver-390 - distro non-free
driver   : nvidia-driver-470-server - distro non-free
driver   : nvidia-driver-470 - distro non-free
driver   : nvidia-driver-535-server - distro non-free
driver   : nvidia-driver-525-server - distro non-free
driver   : nvidia-driver-450-server - distro non-free
driver   : nvidia-driver-525 - distro non-free
driver   : nvidia-driver-535 - distro non-free recommended
driver   : xserver-xorg-video-nouveau - distro free builtin

#### 

lshw -c display #currently used driver

  *-display                 
       description: VGA compatible controller
       product: GM107GLM [Quadro M1000M]
       vendor: NVIDIA Corporation
       physical id: 0
       bus info: pci@0000:01:00.0
       version: a2
       width: 64 bits
       clock: 33MHz
       capabilities: vga_controller bus_master cap_list rom
       configuration: driver=nvidia latency=0
       resources: irq:140 memory:b2000000-b2ffffff memory:a0000000-afffffff memory:b0000000-b1ffffff ioport:4000(size=128) memory:b3080000-b30fffff
  *-graphics
       product: EFI VGA
       physical id: 1
       logical name: /dev/fb0
       capabilities: fb
       configuration: depth=32 resolution=1920,1080
```




## Changes

```bash
prime-select query
prime-select nvidia 

```

```sh

# Check for kernel modules
lsmod | grep nvidia

# Check NVIDIA driver status
nvidia-smi

# check available versions of drivers
ubuntu-drivers devices

# upgrade instead of installing
apt list --upgradable | head -40
sudo apt full-upgrade

# If drivers are missing or you see issues, install/reinstall:
sudo apt update
sudo apt install nvidia-driver-580  # or latest available
```

### change in BIOS
- disable secure boot (some suggested, I already had this setting on)
- force using NVIDIA graphics card, by selecting `discrete graphics card` this was a game changer here or revert to `hybrid`.

## Desiner Compact Keyboard 

Hold for 5 seconds to start pairing `F1+fn` and then it should appear and connect with provided PIN


## Update Chrome 

```sh
sudo apt update && sudo apt install --only-upgrade google-chrome-stable
```

## Update Go

```sh
bash <<'EOF'
set -euo pipefail

export PATH="/usr/local/go/bin:${HOME}/go/bin:${PATH}"

goos=linux
case "$(uname -m)" in
  x86_64) goarch=amd64 ;;
  aarch64|arm64) goarch=arm64 ;;
  *) echo "unsupported arch: $(uname -m)" >&2; exit 1 ;;
esac

latest=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1)
current=$(go env GOVERSION 2>/dev/null || true)
echo "Go current: ${current:-none}  latest: ${latest}"

if [ "$current" != "$latest" ]; then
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
fi

hash -r
go version

gobin=$(go env GOBIN)
[ -n "$gobin" ] || gobin="$(go env GOPATH)/bin"

if [ -d "$gobin" ]; then
  for bin in "$gobin"/*; do
    [ -f "$bin" ] && [ -x "$bin" ] || continue
    pkg=$(go version -m "$bin" 2>/dev/null | awk '$1=="path" {print $2; exit}')
    [ -n "$pkg" ] || continue
    [ "$pkg" = "command-line-arguments" ] && continue
    echo "Updating ${pkg} ($(basename "$bin"))"
    go install "${pkg}@latest"
  done
fi
EOF
```