#!/bin/sh
set -eu
[ "$CONFIGURATION" = Release ] || exit 0

product="$TARGET_BUILD_DIR/$EXECUTABLE_PATH"
[ -x "$product" ] || exit 0
release_dir="$PROJECT_DIR/Release"
release="$release_dir/headcon"
manual="$release_dir/headcon.1"

# Normal Release builds already write here. Only copy from alternate build paths.
mkdir -p "$release_dir"
if [ ! "$product" -ef "$release" ]; then
    temporary=$(mktemp "$release_dir/.headcon.XXXXXX")
    trap 'rm -f "$temporary"' EXIT
    cp "$product" "$temporary"
    chmod 755 "$temporary"
    mv -f "$temporary" "$release"
fi
echo "Installed $release"

/usr/bin/install -m 644 "$PROJECT_DIR/man/headcon.1" "$manual"
echo "Installed $manual"

link_release_file() {
    target=$1
    destination=$2
    directory=$(dirname "$destination")
    if [ -L "$destination" ]; then
        [ "$(readlink "$destination")" != "$target" ] || return 0
    elif [ -e "$destination" ]; then
        echo "error: $destination already exists and is not a symlink." >&2
        exit 1
    fi

    if mkdir -p "$directory" 2>/dev/null && [ -w "$directory" ]; then
        /bin/ln -sfn "$target" "$destination"
    else
        /usr/bin/osascript - "$target" "$directory" "$destination" <<'APPLESCRIPT'
on run argv
    set sourcePath to quoted form of (item 1 of argv)
    set parentPath to quoted form of (item 2 of argv)
    set linkPath to quoted form of (item 3 of argv)
    do shell script "/bin/mkdir -p " & parentPath & " && /bin/ln -sfn " & sourcePath & " " & linkPath with administrator privileges
end run
APPLESCRIPT
    fi
    echo "Linked $destination to $target"
}

link_release_file "$release" /usr/local/bin/headcon
link_release_file "$manual" /usr/local/share/man/man1/headcon.1
