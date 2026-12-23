#!/bin/bash
# Makes the download for other people from the last commit: build/LocalFlow-mac.zip.
# Builds in a neutral folder, because compilers write source paths, and so your user name, into apps.
set -euo pipefail
cd "$(dirname "$0")/.."
work=/private/tmp/localflow-release
private=(-e "$HOME")
for email in "$(git config --global user.email || true)" "$(git log -1 --format=%ae)"; do
  if [ -n "$email" ]; then private+=(-e "$email"); fi
done
rm -rf "$work"
git clone -q --depth 1 "file://$PWD" "$work"
"$work/scripts/build-app.sh"
app="$work/build/LocalFlow.app"
if grep -rqF "${private[@]}" "$app"; then
  echo "The app contains your home folder's path or an email address of yours:" >&2
  grep -rlF "${private[@]}" "$app" >&2
  exit 1
fi
mkdir -p build
rm -f build/LocalFlow-mac.zip
ditto -c -k --keepParent "$app" build/LocalFlow-mac.zip
rm -rf "$work"
shasum -a 256 build/LocalFlow-mac.zip
