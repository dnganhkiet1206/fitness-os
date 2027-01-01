#!/bin/sh
# Builds the site, checks it, and publishes `dist` to the `gh-pages` branch (GitHub Pages).
# Dựng, kiểm rồi đăng web lên GitHub Pages. Chỉ chạy khi Kiệt đã duyệt lần đăng ấy.
set -e
cd "$(dirname "$0")/.."
node build.mjs
node tools/check.mjs
touch dist/.nojekyll
export GIT_INDEX_FILE="$(mktemp -u)"
GIT_DIR="$(git rev-parse --absolute-git-dir)"
export GIT_DIR
git --work-tree=dist add -A -f .
tree=$(git write-tree)
rm -f "$GIT_INDEX_FILE"
git fetch -q origin gh-pages 2>/dev/null && parent="-p $(git rev-parse FETCH_HEAD)" || parent=""
commit=$(git commit-tree "$tree" $parent -m "Web ASCND từ $(git rev-parse --short HEAD)")
git push origin "$commit:refs/heads/gh-pages"
