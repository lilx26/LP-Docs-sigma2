#!/usr/bin/env bash

# Install the scripts and shortcuts from either Sigma 2 desktop bundle.
set -eu

bundle_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ -f "$bundle_dir/start-ai.sh" ]]; then
    scripts=(start-ai.sh stop-ai.sh)
    shortcuts=(start-ai.desktop stop-ai.desktop)
elif [[ -f "$bundle_dir/start-ovms-api.sh" ]]; then
    scripts=(start-ovms-api.sh stop-ovms-api.sh)
    shortcuts=(start-ovms-api.desktop stop-ovms-api.desktop)
else
    echo "❌ No Sigma 2 scripts found beside this installer."
    exit 1
fi

for name in "${scripts[@]}" "${shortcuts[@]}"; do
    [[ -f "$bundle_dir/$name" ]] || { echo "❌ Missing file: $name"; exit 1; }
done

desktop_dir=
if command -v xdg-user-dir >/dev/null 2>&1; then
    desktop_dir=$(xdg-user-dir DESKTOP) || true
fi
[[ -n "$desktop_dir" && "$desktop_dir" != "$HOME" ]] || desktop_dir="$HOME/Desktop"
mkdir -p -- "$desktop_dir"

install_file() {
    local name=$1 destination=$2
    # Replace only the named script or shortcut, including an old symlink.
    local temp_file
    temp_file=$(mktemp "$(dirname -- "$destination")/.sigma2-shortcut-XXXXXX")
    if ! install -m 755 -- "$bundle_dir/$name" "$temp_file" \
        || ! mv -f -- "$temp_file" "$destination"; then
        rm -f -- "$temp_file"
        echo "❌ Could not install $name"
        exit 1
    fi
}

for name in "${scripts[@]}"; do
    install_file "$name" "$HOME/$name"
done
needs_trust=0
for name in "${shortcuts[@]}"; do
    install_file "$name" "$desktop_dir/$name"
    if ! command -v gio >/dev/null 2>&1 \
        || ! gio set "$desktop_dir/$name" metadata::trusted true 2>/dev/null; then
        needs_trust=1
    fi
done

echo "✅ Scripts installed in: $HOME"
echo "✅ Shortcuts installed in: $desktop_dir"
if (( needs_trust )); then
    echo 'ℹ️ Right-click each new desktop shortcut and select Allow Launching.'
fi
echo 'Double-click the start or stop shortcut to use it.'
