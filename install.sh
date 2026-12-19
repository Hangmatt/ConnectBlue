#!/bin/bash
set -euo pipefail

release="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/Release"
app=/Applications/Headcon.app
cli=/usr/local/bin/headcon
manual=/usr/local/share/man/man1/headcon.1

echo "Headcon installer"
case "${1:-}" in
    -h|--help) echo "Usage: $0 [--yes]  (install from $release)"; exit 0 ;;
    ""|--yes) ;;
    *) echo "Usage: $0 [--yes]" >&2; exit 2 ;;
esac
if (( $# > 1 )); then
    echo "Usage: $0 [--yes]" >&2
    exit 2
fi

if [[ ! -x "$release/Headcon.app/Contents/MacOS/Headcon" ||
      ! -x "$release/Headcon.app/Contents/PlugIns/headcon WidgetExtension.appex/Contents/MacOS/headcon WidgetExtension" ||
      ! -x "$release/headcon" || ! -f "$release/headcon.1" ]]; then
    echo "Error: Missing or non-executable release files in $release." >&2
    echo "Check out the complete Release folder from Git or rebuild Headcon Release in Xcode." >&2
    exit 1
fi

if [[ -L "$app" || ( -e "$app" && ! -f "$app/Contents/MacOS/Headcon" ) ||
      -d "$cli" || -d "$manual" ]]; then
    echo "Error: Unexpected file or directory at an installation destination." >&2
    exit 1
fi

printf 'Installing from %s\nExisting copies and CLI links will be replaced at\n  %s\n  %s\n  %s\n' "$release" "$app" "$cli" "$manual"
if [[ ${1:-} != --yes ]]; then
    read -r -p "Quit Headcon before continuing. Install now? [y/N] " answer || answer=n
    case "$answer" in
        y|Y|yes|Yes|YES) ;;
        *) echo "Installation cancelled."; exit 0 ;;
    esac
fi

trap 'echo "Installation failed. Check the error above." >&2' ERR
if (( EUID != 0 )); then
    echo "Administrator access is required."
    sudo -v
fi

echo "Installing Headcon and its widget..."
stage=$(sudo mktemp -d /Applications/.headcon.XXXXXX)
trap 'sudo rm -rf "$stage"' EXIT
sudo ditto "$release/Headcon.app" "$stage/Headcon.app"
if [[ -d "$app" ]]; then
    sudo mv "$app" "$stage/previous.app"
fi
if ! sudo mv "$stage/Headcon.app" "$app"; then
    trap - EXIT
    echo "Error: Could not install Headcon. Staged files are in $stage." >&2
    if [[ -d "$stage/previous.app" ]]; then
        sudo mv "$stage/previous.app" "$app"
    fi
    exit 1
fi

echo "Installing the command-line tool and manual..."
sudo mkdir -p "$(dirname "$cli")" "$(dirname "$manual")"
for path in "$cli" "$manual"; do
    if [[ -L "$path" ]]; then
        sudo unlink "$path"
    fi
done
sudo install -m 755 "$release/headcon" "$cli"
sudo install -m 644 "$release/headcon.1" "$manual"

echo "Installation complete. Open Headcon from Applications to set up the widget."
echo "Run 'headcon --help' or 'man headcon' in Terminal for help."
