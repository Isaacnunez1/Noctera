#!/usr/bin/env bash
# Puts the newest QoreBit, Dilo and Leve installers on noctera.net, between Afina releases.
# Changes only those installers and version.json on the gh-pages branch; the page and Afina's installer stay as published.
# Usage: refresh-site.sh [--dry-run]   (needs gh, jq and push access to origin)
set -euo pipefail
dry=${1:-}
work=$(mktemp -d)
trap 'git worktree remove --force "$work/site" 2>/dev/null || true; rm -rf "$work"' EXIT

git fetch -q --depth 1 origin +gh-pages:refs/remotes/origin/gh-pages
was=$(git rev-parse origin/gh-pages)
git worktree add -q --detach "$work/site" "$was"
site="$work/site"
changed=(); failed=0

refresh() { # name repo
  local name=$1 repo=$2 key tag version have file size
  key=${name,,}
  tag=$(gh api "repos/$repo/releases/latest" --jq .tag_name) || return 1
  version=${tag#v}
  have=$(jq -r --arg k "$key" '.[$k].version // ""' "$site/version.json")
  if [ "$version" = "$have" ] && [ -s "$site/download/$name-Setup.exe" ]; then echo "$name $version is already on the site."; return 0; fi
  gh release download "$tag" --repo "$repo" --pattern "$name-Setup-$version.exe" --dir "$work/$key" || return 1
  file="$work/$key/$name-Setup-$version.exe"
  # A real Windows program of a sensible size, so the button never hands out a broken file.
  size=$(stat -c %s "$file")
  if [ "$(head -c 2 "$file")" != MZ ] || [ "$size" -lt 5000000 ]; then echo "$name $version doesn't look like an installer ($size bytes)."; return 1; fi
  cp "$file" "$site/download/$name-Setup.exe" || return 1
  jq -c --arg k "$key" --arg v "$version" --argjson mb $(((size + 524288) / 1048576)) '.[$k] = {version: $v, mb: $mb}' "$site/version.json" > "$work/version.json" || return 1
  cp "$work/version.json" "$site/version.json" || return 1
  echo "$name: ${have:-none} -> $version"
  changed+=("$name $version")
}

for app in "QoreBit Isaacnunez1/multi-agent-platform" "Dilo Isaacnunez1/Dilo" "Leve Isaacnunez1/Video-Compressor"; do
  # shellcheck disable=SC2086
  refresh $app || { echo "::error::${app%% *} was not refreshed; the site keeps the one it has."; failed=1; }
done

if [ ${#changed[@]} -gt 0 ] && [ "$dry" != --dry-run ]; then
  cd "$site"
  git add -A
  # One commit with no history, as the build publishes it: old installers don't pile up in the repository.
  text=$(IFS=,; echo "Newest installers on the download page: ${changed[*]}")
  commit=$(git -c user.name=github-actions -c user.email=github-actions@users.noreply.github.com commit-tree "$(git write-tree)" -m "$text")
  # If a build published the site meanwhile, it already fetched the newest installers: leave its version alone.
  if ! git push -q --force-with-lease="gh-pages:$was" origin "$commit:refs/heads/gh-pages"; then
    git fetch -q --depth 1 origin +gh-pages:refs/remotes/origin/gh-pages
    [ "$(git rev-parse origin/gh-pages)" != "$was" ] || { echo "::error::The site could not be published."; exit 1; }
    echo "The site was just published by a build; nothing to do."
  fi
fi
exit $failed
