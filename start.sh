#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
OPENCODE_WEB_DIR="${OPENCODE_WEB_DIR:-/home/runner/work/_temp/omgithub-web}"
export PROJECT_DIR PORT OPENCODE_WEB_DIR

/usr/bin/time -p test -f "$PROJECT_DIR/index.html"
/usr/bin/time -p mkdir -p "$OPENCODE_WEB_DIR"

# Install dependencies and build only when this project declares a package build.
if [[ -f "$PROJECT_DIR/package.json" ]]; then
  /usr/bin/time -p npm install --no-audit --no-fund
  if /usr/bin/time -p node -e "process.exit(require('./package.json').scripts?.build ? 0 : 1)"; then
    /usr/bin/time -p npm run build
  fi
fi

STATIC_DIR="$PROJECT_DIR"
if [[ -f "$PROJECT_DIR/dist/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR/dist"
elif [[ -f "$PROJECT_DIR/build/index.html" ]]; then
  STATIC_DIR="$PROJECT_DIR/build"
fi
export STATIC_DIR
/usr/bin/time -p node -e 'const fs=require("fs"); const path=require("path"); const out=path.join(process.env.OPENCODE_WEB_DIR,"deployment-output.json"); fs.writeFileSync(out, JSON.stringify({project:process.env.PROJECT_DIR,directory:path.resolve(process.env.STATIC_DIR)}))'

# Keep the static server in the foreground for the controller-owned tmux session.
/usr/bin/time -p node --input-type=module <<'NODE'
import { createServer } from 'node:http';
import { readFileSync, statSync } from 'node:fs';
import { extname, resolve, join } from 'node:path';
const root = resolve(process.env.STATIC_DIR);
const mime = {'.html':'text/html; charset=utf-8','.css':'text/css','.js':'application/javascript','.json':'application/json','.svg':'image/svg+xml','.png':'image/png','.jpg':'image/jpeg','.jpeg':'image/jpeg','.webp':'image/webp'};
const server = createServer((req, res) => {
  try {
    const pathname = decodeURIComponent(new URL(req.url, 'http://localhost').pathname);
    const candidate = resolve(root, `.${pathname}`);
    if (candidate !== root && !candidate.startsWith(root + '/')) { res.writeHead(403); res.end('Forbidden'); return; }
    const file = statSync(candidate).isDirectory() ? join(candidate, 'index.html') : candidate;
    const data = readFileSync(file);
    res.writeHead(200, {'Content-Type': mime[extname(file)] || 'application/octet-stream', 'Cache-Control':'no-cache'});
    res.end(data);
  } catch { res.writeHead(404); res.end('Not found'); }
});
server.listen(Number(process.env.PORT), '0.0.0.0', () => console.log(`Serving ${root} on ${process.env.PORT}`));
for (const signal of ['SIGINT','SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)));
NODE
