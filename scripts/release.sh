#!/bin/bash
# Makes the download for other people from the last commit: build/LocalFlow-mac.zip.
# Builds in a neutral folder, because compilers write source paths, and so your user name, into apps.
set -euo pipefail
cd "$(dirname "$0")/.."
work=/private/tmp/localflow-release
rm -rf "$work"
git clone -q --depth 1 "file://$PWD" "$work"
"$work/scripts/build-app.sh"
app="$work/build/LocalFlow.app"
if grep -rqF -e "$HOME" -e "$(git log -1 --format=%ae)" "$app"; then
  echo "The app contains your home folder's path or your email address:" >&2
  grep -rlF -e "$HOME" -e "$(git log -1 --format=%ae)" "$app" >&2
  exit 1
fi
mkdir -p build
rm -f build/LocalFlow-mac.zip
ditto -c -k --keepParent "$app" build/LocalFlow-mac.zip
rm -rf "$work"
shasum -a 256 build/LocalFlow-mac.zip
