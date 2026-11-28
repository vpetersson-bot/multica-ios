#!/usr/bin/env bash
# Regenerates Tests/MulticaKitTests/Fixtures/yjs.json from the real yjs,
# y-protocols, lib0 and the Multica editor's Markdown codec, and can run the
# Hocuspocus end-to-end harness the gated CollabEndToEndTests join.
#
#   scripts/collab-fixtures/setup.sh <multica checkout> [work dir]
#   (cd <work dir> && bun run src/gen.ts <repo>/Tests/MulticaKitTests/Fixtures/yjs.json)
#   (cd <work dir> && bun run src/e2e.ts 18095) &
#   MULTICA_COLLAB_E2E_URL=http://127.0.0.1:18095 swift test --filter CollabEndToEndTests
set -euo pipefail
web=${1:?path to a multica-ai/multica checkout}
work=${2:-$(mktemp -d)}
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$work/src/packages"
for pkg in views ui core; do rm -rf "$work/src/packages/$pkg"; cp -R "$web/packages/$pkg" "$work/src/packages/$pkg"; done
find "$work/src/packages" -name node_modules -prune -exec rm -rf {} +
find "$work/src/packages" \( -name tsconfig.json -o -name package.json \) -delete
cp "$web/apps/collab/src/dom.ts" "$here/gen.ts" "$here/e2e.ts" "$work/src/"
cat > "$work/tsconfig.json" <<'JSON'
{ "compilerOptions": { "baseUrl": ".", "paths": {
  "@multica/views/*": ["src/packages/views/*"],
  "@multica/ui/*": ["src/packages/ui/*"],
  "@multica/core/*": ["src/packages/core/*"] } } }
JSON
cd "$work"
[ -f package.json ] || echo '{"name":"collab-fixtures","private":true,"type":"module"}' > package.json
bun add yjs@13.6.33 y-protocols@1.0.7 lib0 @hocuspocus/server@4.9.0 @hocuspocus/provider@4.9.0 crossws \
  @tiptap/core@3.31.3 @tiptap/extension-code-block-lowlight@3.31.3 @tiptap/extension-highlight@3.31.3 \
  @tiptap/extension-image@3.31.3 @tiptap/extension-link@3.31.3 @tiptap/extension-list@3.31.3 \
  @tiptap/extension-mention@3.31.3 @tiptap/extension-table@3.31.3 @tiptap/extension-table-cell@3.31.3 \
  @tiptap/extension-table-header@3.31.3 @tiptap/extension-table-row@3.31.3 @tiptap/markdown@3.31.3 \
  @tiptap/pm@3.31.3 @tiptap/starter-kit@3.31.3 @tiptap/y-tiptap@3.3.1 lowlight marked@17 happy-dom \
  linkify-it@5.0.0 mdast-util-from-markdown
echo "ready in $work"
