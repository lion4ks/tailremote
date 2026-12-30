#!/bin/bash
# Merges the newest upstream release into ventura-intel, builds, installs and pushes.
set -euo pipefail
cd "$(dirname "$0")"
if [ "$(git branch --show-current)" != ventura-intel ] || [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  echo "Expected a clean ventura-intel branch. Paste the output of 'git status' into the chat."
  exit 1
fi
git remote get-url upstream >/dev/null 2>&1 || git remote add upstream https://github.com/LewisOrton/tailremote.git
git config user.name >/dev/null || git config user.name lion4ks
git config user.email >/dev/null || git config user.email lion4ks@users.noreply.github.com
git fetch -q --tags upstream
latest=$(git tag --list 'v[0-9]*' --sort=-v:refname | head -1)
echo "Newest release: $latest"
if ! git merge --no-edit "$latest"; then
  git diff --name-only --diff-filter=U | pbcopy
  git merge --abort
  echo "The new release conflicts with our changes. The file list is on your clipboard: paste it into the chat."
  exit 1
fi
./build-ventura.sh
git push origin ventura-intel
