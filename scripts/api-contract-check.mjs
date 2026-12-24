#!/usr/bin/env node
// Phase 2: check that every /api path the Web, Flutter and Electron clients
// call matches a route a backend service registers.
//
// Usage: node scripts/api-contract-check.mjs [--json]
// Needs Go (reads backend routes with backend/internal/routecontract/routelist).
// Checks paths only, not HTTP methods.
// Exit 0 when every client path matches, 1 when some do not, 2 when blocked.
//
// Client paths come from string and template literals that start with /api/.
// Template expressions (${...}) count as one path segment, and query strings
// are ignored. A literal that is only the start of real routes (a base URL
// the code extends) is listed under basePaths rather than failed.

import { execFileSync } from 'node:child_process';
import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const SERVICES = ['auth', 'chat', 'call', 'feed', 'translate'];
export const CLIENTS = {
  web: { dir: 'frontend/src', ext: ['.ts', '.tsx'] },
  flutter: { dir: 'mobile/lib', ext: ['.dart'] },
  desktop: { dir: 'desktop', ext: ['.cjs', '.js', '.mjs'], skip: ['node_modules', 'dist', 'release'] },
};
// Gateway-level routes that are not owned by a backend service.
const GATEWAY = ['GET /api/health'];

function walk(dir, ext, skip = []) {
  const out = [];
  for (const name of readdirSync(dir)) {
    if (skip.includes(name) || name.startsWith('.')) continue;
    const full = path.join(dir, name);
    const st = statSync(full);
    if (st.isDirectory()) out.push(...walk(full, ext, skip));
    else if (ext.includes(path.extname(name)) && !/\.(test|spec)\.|_test\.dart$/.test(name)) out.push(full);
  }
  return out;
}

// Normalize a client literal into a path pattern with {} segments.
export function normalizeClientPath(literal) {
  let p = literal.replace(/\$[A-Za-z_][A-Za-z0-9_]*/g, '{}');
  p = p.split(/[?#]/)[0];
  // `views${query}`: an interpolation glued to a segment is a query suffix.
  p = p.replace(/([^/{}])\{\}$/, '$1');
  if (p.length > 1) p = p.replace(/\/+$/, '');
  return p;
}

// Read the string literal that starts at `start` (the opening quote), replace
// ${...} interpolations (nested braces and quotes included) with {}, and
// return the text plus the index after the closing quote.
export function readLiteral(text, start) {
  const quote = text[start];
  let out = '';
  let i = start + 1;
  while (i < text.length && text[i] !== quote) {
    if (text[i] === '\\') {
      out += text[i + 1] ?? '';
      i += 2;
    } else if (text[i] === '$' && text[i + 1] === '{') {
      let depth = 1;
      i += 2;
      while (i < text.length && depth > 0) {
        if (text[i] === '{') depth += 1;
        else if (text[i] === '}') depth -= 1;
        i += 1;
      }
      out += '{}';
    } else if (text[i] === '\n' && quote !== '`') {
      break;
    } else {
      out += text[i];
      i += 1;
    }
  }
  return { value: out, end: i + 1 };
}

// Dart has no backtick strings: a backtick there is doc-comment markup.
export function extractClientPaths(text, { dart = false } = {}) {
  const found = new Set();
  const re = dart ? /['"]\/api(?=[/'"?])/g : /['"`]\/api(?=[/'"`?])/g;
  let m;
  while ((m = re.exec(text))) {
    const { value, end } = readLiteral(text, m.index);
    re.lastIndex = end;
    const p = normalizeClientPath(value);
    if (p.startsWith('/api/')) found.add(p); // skip bare "/api" base URLs
  }
  return found;
}

function segmentsMatch(pattern, candidate) {
  const a = pattern.split('/');
  const b = candidate.split('/');
  if (a[a.length - 1].endsWith('...}')) {
    if (b.length < a.length - 1) return false;
  } else if (a.length !== b.length) {
    return false;
  }
  return a.every((seg, i) => {
    if (seg.endsWith('...}')) return true;
    const isWild = seg.startsWith('{') && seg.endsWith('}');
    return isWild || b[i] === '{}' || seg === b[i];
  });
}

export function matchRoute(routes, clientPath) {
  return routes.some((r) => segmentsMatch(r.split(' ')[1].replace(/\{\$\}$/, ''), clientPath));
}

// A base URL such as '/api/feed/travel/me' that is only ever extended.
export function matchPrefix(routes, clientPath) {
  const n = clientPath.split('/').length;
  return routes.some((r) => {
    const segs = r.split(' ')[1].split('/');
    return segs.length > n && segmentsMatch(segs.slice(0, n).join('/'), clientPath);
  });
}

function backendRoutes() {
  const out = execFileSync('go', ['run', './internal/routecontract/routelist', ...SERVICES.map((s) => `./cmd/${s}`)],
    { cwd: path.join(ROOT, 'backend'), encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
  return [...Object.values(JSON.parse(out)).flat(), ...GATEWAY];
}

function main() {
  let routes;
  try {
    routes = backendRoutes();
  } catch {
    return { report: { status: 'BLOCKED', reason: 'cannot read backend routes (Go required)' }, code: 2 };
  }
  const clients = {};
  let unmatched = 0;
  for (const [name, cfg] of Object.entries(CLIENTS)) {
    const paths = new Map();
    for (const file of walk(path.join(ROOT, cfg.dir), cfg.ext, cfg.skip)) {
      for (const p of extractClientPaths(readFileSync(file, 'utf8'), { dart: file.endsWith('.dart') })) {
        if (!paths.has(p)) paths.set(p, path.relative(ROOT, file));
      }
    }
    const missing = [];
    const bases = [];
    for (const [p, file] of paths) {
      if (matchRoute(routes, p)) continue;
      if (matchPrefix(routes, p)) bases.push(p);
      else missing.push({ path: p, file });
    }
    unmatched += missing.length;
    clients[name] = { paths: paths.size, unmatched: missing.sort((a, b) => a.path.localeCompare(b.path)), basePaths: [...new Set(bases)].sort() };
  }
  const status = unmatched ? 'FAIL' : 'PASS';
  return { report: { status, backendRoutes: routes.length, clients }, code: unmatched ? 1 : 0 };
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);
if (isMain) {
  const { report, code } = main();
  process.stdout.write(`${JSON.stringify(report, null, 2)}\n`);
  process.exitCode = code;
}
