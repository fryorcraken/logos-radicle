#!/usr/bin/env bash
# Publish the packages in ./dist as the rolling nightly release.
#
# The order is what makes it safe to stop anywhere and re-run:
#   1. the packages, under names that carry the version, so the index that is
#      live still points at files that exist;
#   2. the index, which makes this build the one Basecamp offers;
#   3. the tag, which nightly.yml reads as "this commit is published";
#   4. the previous build's files, which nothing points at any more.
#
# Needs: GH_TOKEN, GH_REPO, TAG, VERSION, GITHUB_SHA.
set -euo pipefail

notes=$(cat <<NOTES
**Version $VERSION**, built from [\`${GITHUB_SHA:0:7}\`](https://github.com/$GH_REPO/commits/$GITHUB_SHA). An unreleased build of \`main\`, replaced by the next one.

In Basecamp's package manager, add this repository:

\`\`\`
https://raw.githubusercontent.com/$GH_REPO/main/nightly/logos-repo.json
\`\`\`

Then install **Radicle Module** first and **Radicle** second. The \`.lgx\` files below are the same two packages, for installing from a file.
NOTES
)

# A draft creates no tag, so a first run that fails is not taken for published.
if ! gh release view "$TAG" > /dev/null 2>&1; then
  gh release create "$TAG" --draft --prerelease --target "$GITHUB_SHA" \
    --title Nightly --notes "The first nightly is uploading."
fi

gh release upload "$TAG" dist/*.lgx --clobber
gh release upload "$TAG" dist/*.png --clobber
gh release upload "$TAG" dist/index.json --clobber

if gh api "repos/$GH_REPO/git/ref/tags/$TAG" > /dev/null 2>&1; then
  gh api -X PATCH "repos/$GH_REPO/git/refs/tags/$TAG" \
    -f sha="$GITHUB_SHA" -F force=true > /dev/null
fi
gh release edit "$TAG" --draft=false --prerelease --latest=false \
  --target "$GITHUB_SHA" --notes "$notes"

gh release view "$TAG" --json assets --jq '.assets[].name' > "$RUNNER_TEMP/assets"
while read -r name; do
  [ -e "dist/$name" ] || gh release delete-asset "$TAG" "$name" --yes
done < "$RUNNER_TEMP/assets"
