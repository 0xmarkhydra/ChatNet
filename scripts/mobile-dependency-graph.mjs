// Lex Dart directive preambles, not arbitrary declarations or function bodies.
// Treat conditional alternatives as potential dependencies in the same graph.
// This is a source policy, not a replacement for the Dart analyzer.
import { posix } from 'node:path';

function* tokens(source) {
  let i = source.startsWith('#!') ? source.indexOf('\n') : 0;
  if (i < 0) return;
  const len = source.length;
  while (i < len) {
    if (/\s/.test(source[i])) { i++; continue; }
    if (source.startsWith('//', i)) {
      i = source.indexOf('\n', i);
      if (i < 0) break;
      continue;
    }
    if (source.startsWith('/*', i)) {
      let depth = 1;
      i += 2;
      while (i < len && depth) {
        if (source.startsWith('/*', i)) { depth++; i += 2; }
        else if (source.startsWith('*/', i)) { depth--; i += 2; }
        else i++;
      }
      continue;
    }
    const begin = i;
    const raw = source[i] === 'r' && (source[i + 1] === "'" || source[i + 1] === '"');
    if (raw) i++;
    if (source[i] === "'" || source[i] === '"') {
      const delimiter = source.startsWith(source[i].repeat(3), i) ? source[i].repeat(3) : source[i];
      i += delimiter.length;
      let value = '', valid = true;
      while (i < len && !source.startsWith(delimiter, i)) {
        if (!raw && (source[i] === '\\' || source[i] === '$')) {
          // Directive URIs must be literal. Unsupported escapes/interpolation
          // are not silently interpreted as a different internal path.
          valid = false;
          if (source[i] === '\\' && i + 1 < len) { value += source.slice(i, i + 2); i += 2; continue; }
        }
        value += source[i++];
      }
      if (i < len) i += delimiter.length;
      else valid = false;
      yield { kind: 'string', value, valid, offset: begin };
      continue;
    }
    const id = /^[A-Za-z_$][A-Za-z0-9_$]*/.exec(source.slice(i));
    if (id) {
      yield { kind: 'id', value: id[0], offset: i };
      i += id[0].length;
      continue;
    }
    yield { kind: 'symbol', value: source[i], offset: i++ };
  }
}

export function dartLibraryDirectives(source) {
  const iterator = tokens(source);
  const directives = [], invalid = [];
  let current = iterator.next().value;
  const take = () => {
    const token = current;
    current = iterator.next().value;
    return token;
  };
  const line = token => source.slice(0, token?.offset ?? 0).split('\n').length;
  const isSymbol = (token, value) => token?.kind === 'symbol' && token.value === value;

  function skipGroup(open = '(', close = ')') {
    if (!isSymbol(current, open)) return false;
    take();
    let depth = 1;
    while (current && depth) {
      const token = take();
      if (isSymbol(token, open)) depth++;
      else if (isSymbol(token, close)) depth--;
    }
    return depth === 0;
  }

  function skipStatement() {
    while (current) {
      if (isSymbol(take(), ';')) return true;
    }
    return false;
  }

  function skipAnnotation() {
    take();
    while (current?.kind === 'id') {
      take();
      if (isSymbol(current, '<') && !skipGroup('<', '>')) return false;
      if (!isSymbol(current, '.')) break;
      take();
    }
    return !isSymbol(current, '(') || skipGroup();
  }

  while (current) {
    const keyword = current;
    if (isSymbol(keyword, '@')) {
      if (!skipAnnotation()) {
        invalid.push({ line: line(keyword), detail: 'incomplete directive annotation' });
        break;
      }
      continue;
    }
    if (keyword.kind !== 'id' || !['library', 'import', 'export', 'part'].includes(keyword.value)) break;
    const kind = take().value;
    if (kind === 'library' || (kind === 'part' && current?.value === 'of')) {
      if (!skipStatement()) break;
      continue;
    }

    const uris = [];
    function readUri() {
      const token = take();
      if (token?.kind !== 'string' || !token.valid) {
        invalid.push({ line: line(token ?? keyword), detail: 'non-literal or missing Dart directive URI' });
        return false;
      }
      uris.push({ path: token.value, line: line(token) });
      return true;
    }
    if (!readUri()) break;
    if (kind !== 'part') {
      while (current?.kind === 'id' && current.value === 'if') {
        take();
        if (!skipGroup()) {
          invalid.push({ line: line(keyword), detail: 'invalid conditional directive' });
          break;
        }
        if (!readUri()) break;
      }
    }
    directives.push({ kind, uris });
    if (!skipStatement()) {
      invalid.push({ line: line(keyword), detail: 'unterminated Dart directive' });
      break;
    }
  }
  return { directives, invalid };
}

function localTarget(source, uri) {
  if (uri.startsWith('package:soco/')) {
    return posix.normalize('mobile/lib/' + uri.slice('package:soco/'.length));
  }
  if (uri.startsWith('dart:') || uri.startsWith('package:')) return null;
  return posix.normalize(posix.join(posix.dirname(source), uri));
}

// Tarjan's algorithm identifies strongly connected libraries in O(V + E).
function cyclicComponents(graph) {
  let index = 0;
  const ids = new Map(), low = new Map(), stack = [], onStack = new Set();
  const cycles = [];
  function visit(node) {
    ids.set(node, index);
    low.set(node, index++);
    stack.push(node);
    onStack.add(node);
    for (const next of graph.get(node)) {
      if (!ids.has(next)) {
        visit(next);
        low.set(node, Math.min(low.get(node), low.get(next)));
      } else if (onStack.has(next)) {
        low.set(node, Math.min(low.get(node), ids.get(next)));
      }
    }
    if (ids.get(node) !== low.get(node)) return;
    const component = [];
    let member;
    do {
      member = stack.pop();
      onStack.delete(member);
      component.push(member);
    } while (member !== node);
    if (component.length > 1 || graph.get(node).has(node)) cycles.push(component.sort());
  }
  for (const node of graph.keys()) {
    if (!ids.has(node)) visit(node);
  }
  return cycles;
}

export function libraryGraphFindings(sources) {
  const paths = new Set(Object.keys(sources));
  const parents = new Map(), edges = [], issues = [];
  for (const [source, body] of Object.entries(sources)) {
    const { directives, invalid } = dartLibraryDirectives(body);
    for (const item of invalid) issues.push({ file: source, rule: 'dart-directive', ...item });
    for (const { kind, uris } of directives) {
      for (const uri of uris) {
        const target = localTarget(source, uri.path);
        if (target === null) continue;
        if (!paths.has(target)) {
          issues.push({ file: source, line: uri.line, rule: 'missing-local-library', detail: target });
          continue;
        }
        if (kind === 'part') {
          const previous = parents.get(target);
          if (previous && previous !== source) {
            issues.push({ file: source, line: uri.line, rule: 'duplicate-part-owner', detail: target });
          } else {
            parents.set(target, source);
          }
        } else {
          edges.push({ source, target, line: uri.line });
        }
      }
    }
  }

  const owner = file => parents.get(file) ?? file;
  const graph = new Map([...paths].sort().map(file => [owner(file), new Set()]));
  for (const edge of edges) graph.get(owner(edge.source)).add(owner(edge.target));
  for (const members of cyclicComponents(graph)) {
    const set = new Set(members);
    const edge = edges.find(e => set.has(owner(e.source)) && set.has(owner(e.target)));
    issues.push({
      file: edge?.source ?? members[0],
      line: edge?.line ?? 1,
      rule: 'library-dependency-cycle',
      detail: 'strongly connected libraries: ' + members.join(', '),
    });
  }
  return issues.sort((a, b) => a.file.localeCompare(b.file) || a.line - b.line || a.rule.localeCompare(b.rule));
}
