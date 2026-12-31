import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync } from 'node:fs';
import { posix as path } from 'node:path';
import { pathToFileURL } from 'node:url';
import { libraryGraphFindings } from './mobile-dependency-graph.mjs';

// Text checks intentionally check new debt; dependency cycles are a full-graph invariant.
// Text patterns are a guardrail, not a substitute for Dart analysis or review.
export function findings(file, source) {
  const result = [];
  const add = (rule, detail, index = 0) => result.push({
    rule, detail, line: source.slice(0, index).split('\n').length,
  });
  const scan = (rule, pattern) => {
    for (const m of source.matchAll(pattern)) {
      // Ignore standalone comments; inline suppressions are checked separately.
      if (rule !== 'lint-suppression' && /^\s*\/\//.test(source.slice(source.lastIndexOf('\n', m.index) + 1, m.index))) continue;
      add(rule, m[0].replace(/\s+/g, ' ').trim(), m.index);
    }
  };
  const primitive = 'mobile/lib/core/widgets/app_icon.dart';
  scan('legacy-icon', /\b(?:Icons|CupertinoIcons)\.\w+/g);
  if (file !== primitive) {
    scan('raw-icon', /\bIcon\s*\(\s*(?:\w+\.)?\w*/g);
    scan('icon-package', /(?:import|export)\s+['"]package:(?:lucide_icons_flutter|cupertino_icons|font_awesome_flutter|phosphor_flutter|material_design_icons_flutter|iconsax)[^'"]*['"]/g);
  }
  if (file !== 'mobile/lib/presentation/chat_rich_media.dart') {
    scan('sticker-provider', /['"](?:https?:\/\/)?(?:[\w-]+\.)*(?:giphy\.com|tenor\.com|remove\.bg|giphy\.gif)[^'"]*['"]/gi);
    scan('sticker-config', /\bString\.fromEnvironment\s*\(\s*['"](?:GIPHY|TENOR|REMOVE_BG)[^'"]*['"]/g);
  }
  // Colours and type sizes come from SovoColors / SovoText (core/theme), which
  // is the only place allowed to define raw values. Colors.transparent is not
  // a colour choice, so it stays allowed everywhere.
  if (!file.startsWith('mobile/lib/core/theme/')) {
    scan('raw-color', /\bColor\s*\(\s*0x[0-9A-Fa-f]+\s*\)|\bColor\.from(?:ARGB|RGBO)\s*\([^)]*\)|\bColors\.(?!transparent\b)\w+(?:\.\w+|\[\d+\])?/g);
    scan('literal-font-size', /\bfontSize\s*:\s*\d+(?:\.\d+)?/g);
  }
  scan('lint-suppression', /\/\/\s*ignore(?:_for_file)?:[^\r\n]+/g);
  // High-confidence literal UI copy only. Dynamic/user content and numeric labels
  // are not translations. Review covers other UI copy and all five locales.
  scan('literal-ui-copy', /\b(?:Text\s*\(\s*|(?:tooltip|labelText|hintText|semanticLabel)\s*:\s*)['"][A-Za-zÀ-ỹ][^'"\n$]*['"]/gu);
  const local = file.slice('mobile/lib/'.length);
  const owner = /^features\/([^/]+)\//.exec(local)?.[1];
  for (const m of source.matchAll(/\b(?:import|export)\s+['"]([^'"]+)['"]/g)) {
    const spec = m[1];
    let target;
    if (spec.startsWith('package:soco/')) target = spec.slice('package:soco/'.length);
    else if (!/^[\w-]+:/.test(spec)) target = path.normalize(path.join(path.dirname(local), spec));
    else if (owner && local.includes('/models/') && spec.startsWith('package:flutter/')) {
      add('model-ui', spec, m.index);
      continue;
    } else continue;
    const targetOwner = /^features\/([^/]+)\//.exec(target)?.[1];
    if (local.startsWith('core/') && targetOwner) add('core-feature', spec, m.index);
    if (owner && targetOwner && owner !== targetOwner && target !== 'features/' + targetOwner + '/' + targetOwner + '.dart') {
      add('cross-feature', spec, m.index);
    }
    if (owner && local.includes('/presentation/') && target.startsWith('core/api/')) add('presentation-api', spec, m.index);
    if (owner && local.includes('/models/') && target.includes('/presentation/')) add('model-ui', spec, m.index);
  }
  return result;
}

export function newFindings(file, before, after) {
  if (after === null) return [];
  const key = ({rule, detail}) => rule + '\0' + detail;
  const old = new Map();
  for (const item of findings(file, before ?? '')) old.set(key(item), (old.get(key(item)) ?? 0) + 1);
  const added = findings(file, after).filter(item => {
    const count = old.get(key(item)) ?? 0;
    if (!count) return true;
    old.set(key(item), count - 1);
    return false;
  });
  if (before === null && !/^mobile\/lib\/(?:core|features|demo)\//.test(file)) {
    added.unshift({rule: 'new-file-structure', detail: 'Place new Dart files under core/, features/<owner>/ or demo/.', line: 1});
  }
  return added;
}

// Findings that leave one changed file and appear in another in the same diff
// were moved, not added (for example when a large screen is split into part
// files). Each removed finding offsets one added finding with the same rule
// and text anywhere in the change. Structure findings are never offset.
export function newFindingsForChange(changes) {
  // Whitespace is ignored so that re-formatting moved code still matches.
  const key = ({rule, detail}) => rule + '\0' + detail.replace(/\s+/g, '');
  const pool = new Map();
  const perFile = changes.map(({file, before, after}) => {
    if (after !== null) {
      const now = new Map();
      for (const item of findings(file, after)) now.set(key(item), (now.get(key(item)) ?? 0) + 1);
      for (const item of findings(file, before ?? '')) {
        const k = key(item);
        if (now.get(k)) now.set(k, now.get(k) - 1);
        else pool.set(k, (pool.get(k) ?? 0) + 1);
      }
    } else {
      for (const item of findings(file, before ?? '')) pool.set(key(item), (pool.get(key(item)) ?? 0) + 1);
    }
    return {file, added: newFindings(file, before, after)};
  });
  return perFile.map(({file, added}) => ({
    file,
    added: added.filter(item => {
      if (item.rule === 'new-file-structure') return true;
      const count = pool.get(key(item)) ?? 0;
      if (!count) return true;
      pool.set(key(item), count - 1);
      return false;
    }),
  }));
}

function run() {
  const git = (...args) => execFileSync('git', args, {encoding: 'utf8', maxBuffer: 32 * 1024 * 1024});
  process.chdir(git('rev-parse', '--show-toplevel').trim());
  const base = git('merge-base', process.argv[2] ?? 'origin/main', 'HEAD').trim();
  const changed = new Set([
    ...git('diff', '--name-only', '--no-renames', '-z', base, '--', 'mobile/lib').split('\0'),
    ...git('ls-files', '--others', '--exclude-standard', '-z', '--', 'mobile/lib').split('\0'),
  ].filter(file => file.endsWith('.dart')));
  let count = 0;
  const changes = [...changed].map(file => {
    const tracked = git('ls-tree', '-r', '--name-only', base, '--', file).trim();
    return {
      file,
      before: tracked ? git('show', base + ':' + file) : null,
      after: existsSync(file) ? readFileSync(file, 'utf8') : null,
    };
  });
  for (const {file, added} of newFindingsForChange(changes)) {
    for (const item of added) {
      console.error(file + ':' + item.line + ' [' + item.rule + '] ' + item.detail);
      count++;
    }
  }
  const sourceFiles = new Set(git('ls-files', '-c', '-o', '--exclude-standard', '-z', '--', 'mobile/lib').split('\0').filter(file => file.endsWith('.dart') && existsSync(file)));
  const sources = Object.fromEntries([...sourceFiles].map(file => [file, readFileSync(file, 'utf8')]));
  const graphIssues = libraryGraphFindings(sources);
  for (const item of graphIssues) {
    console.error(item.file + ':' + item.line + ' [' + item.rule + '] ' + item.detail);
  }
  console.log('Mobile dependency graph: ' + sourceFiles.size + ' Dart files, ' + graphIssues.length + ' findings.');
  console.log('Mobile policy: ' + changed.size + ' changed Dart files, ' + count + ' new findings (base ' + base.slice(0, 8) + ').');
  if (count || graphIssues.length) process.exitCode = 1;
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) run();