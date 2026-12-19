#!/bin/bash
set -euo pipefail

release="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/Release"
app=/Applications/Headcon.app
cli=/usr/local/bin/headcon
manual=/usr/local/share/man/man1/headcon.1

echo "=== Headcon Setup ==="
usage="Usage: $0 [install|uninstall] [--yes]"
action=""
case "${1:-}" in
    -h|--help) echo "$usage"; echo "--yes skips confirmation and defaults to install."; exit 0 ;;
    install|uninstall) action=$1; shift ;;
    --yes) action=install ;;
esac
if (( $# > 1 )) || [[ $# == 1 && $1 != --yes ]]; then
    echo "$usage" >&2
    exit 2
fi

while [[ -z "$action" ]]; do
    echo "1) Install Headcon"
    echo "2) Uninstall Headcon"
    echo "Q) Quit"
    read -r -p "Choose an option [1/2/Q]: " choice || choice=q
    case "$choice" in
        1|i|I|install) action=install ;;
        2|u|U|uninstall) action=uninstall ;;
        q|Q|"") echo "Setup cancelled."; exit 0 ;;
        *) echo "Please enter 1, 2, or Q." ;;
    esac
done

if [[ "$action" == install && ( ! -x "$release/Headcon.app/Contents/MacOS/Headcon" ||
      ! -x "$release/Headcon.app/Contents/PlugIns/headcon WidgetExtension.appex/Contents/MacOS/headcon WidgetExtension" ||
      ! -x "$release/headcon" || ! -f "$release/headcon.1" ) ]]; then
    echo "Error: Missing or non-executable release files in $release." >&2
    echo "Check out the complete Release folder from Git or rebuild Headcon Release in Xcode." >&2
    exit 1
fi

if [[ -L "$app" || ( -e "$app" && ! -f "$app/Contents/MacOS/Headcon" ) ||
      -d "$cli" || -d "$manual" ]]; then
    echo "Error: Unexpected file or directory at an installation destination." >&2
    exit 1
fi

if [[ "$action" == install ]]; then
    echo "Installing from $release"
    echo "Existing copies and links will be replaced at"
else
    if [[ ! -e "$app" && ! -e "$cli" && ! -L "$cli" && ! -e "$manual" && ! -L "$manual" ]]; then
        echo "Headcon is already uninstalled."
        exit 0
    fi
    echo "Settings and logs will be kept."
    echo "The following items will be removed if present"
fi
printf '  %s\n' "$app" "$cli" "$manual"
if [[ ${1:-} != --yes ]]; then
    read -r -p "Quit Headcon before continuing. Proceed with $action? [y/N] " answer || answer=n
    case "$answer" in
        y|Y|yes|Yes|YES) ;;
        *) echo "Setup cancelled."; exit 0 ;;
    esac
fi

trap 'echo "Headcon $action failed. Check the error above." >&2' ERR
if (( EUID != 0 )); then
    echo "Administrator access is required."
    sudo -v
fi

if [[ "$action" == uninstall ]]; then
    echo "Removing Headcon, its widget, the command-line tool, and the manual..."
    sudo rm -rf "$app"
    sudo rm -f "$cli" "$manual"
    echo "Headcon uninstalled. Settings and logs were kept."
    exit 0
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
