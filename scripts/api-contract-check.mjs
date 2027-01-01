#!/usr/bin/env node
// Phase 2: check that every /api path the Web, Flutter and Electron clients
// call matches a route a backend service registers.
//
// Usage: node scripts/api-contract-check.mjs [--json]
// Uses the same source inventory as the OpenAPI route check (including loops).
// Checks client paths only, not HTTP methods or runtime behavior.
// Exit 0 when inventory and client paths match, 1 on mismatch, 2 when blocked.
//
// Client paths come from string and template literals that start with /api/.
// Template expressions (${...}) count as one path segment, and query strings
// are ignored. A literal that is only the start of real routes (a base URL
// the code extends) is listed under basePaths rather than failed.

import { readdirSync, readFileSync, statSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { collectRoutes, compareRoutes } from './check-openapi-routes.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const CLIENTS = {
  web: { dir: 'frontend/src', ext: ['.ts', '.tsx'] },
  flutter: { dir: 'mobile/lib', ext: ['.dart'] },
  desktop: { dir: 'desktop', ext: ['.cjs', '.js', '.mjs'], skip: ['node_modules', 'dist', 'release'] },
};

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
        // Braces inside nested string literals are data, not expression delimiters.
        if (text[i] === "'" || text[i] === '"' || text[i] === '`') {
          i = readLiteral(text, i).end;
          continue;
        }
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

export function backendRouteInventory(root = ROOT) {
  const operations = collectRoutes(path.join(root, 'backend/cmd'));
  if (operations.size === 0) throw new Error('no public route registrations found');
  const { paths } = JSON.parse(readFileSync(path.join(root, 'docs/03-interfaces/openapi.json'), 'utf8'));
  return { routes: [...operations.keys()].sort(), ...compareRoutes(operations, paths) };
}

export function main(root = ROOT) {
  let inventory;
  try {
    inventory = backendRouteInventory(root);
  } catch {
    return { report: { status: 'BLOCKED', reason: 'cannot read backend route inventory or OpenAPI' }, code: 2 };
  }
  const { routes, missing, extra } = inventory;
  if (missing.length || extra.length) {
    return { report: { status: 'FAIL', backendRoutes: routes.length, inventory: { missing, extra } }, code: 1 };
  }
  const clients = {};
  let unmatched = 0;
  for (const [name, cfg] of Object.entries(CLIENTS)) {
    const paths = new Map();
    for (const file of walk(path.join(root, cfg.dir), cfg.ext, cfg.skip)) {
      for (const p of extractClientPaths(readFileSync(file, 'utf8'), { dart: file.endsWith('.dart') })) {
        if (!paths.has(p)) paths.set(p, path.relative(root, file));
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
