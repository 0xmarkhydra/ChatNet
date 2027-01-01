import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { css, dart, load, parseHex, paths, validate } from './sovo-tokens.mjs';

const tokens = load();

const luminance = (hex) => {
  const { rgb } = parseHex(hex);
  const [r, g, b] = [0, 2, 4].map((i) => {
    const c = parseInt(rgb.slice(i, i + 2), 16) / 255;
    return c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const contrast = (a, b) => {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
};

// Flattens a translucent colour onto the opaque surface behind it.
const over = (hex, surface) => {
  const { rgb, alpha } = parseHex(hex);
  const a = parseInt(alpha, 16) / 255;
  const base = parseHex(surface).rgb;
  return `#${[0, 2, 4]
    .map((i) => Math.round(parseInt(rgb.slice(i, i + 2), 16) * a + parseInt(base.slice(i, i + 2), 16) * (1 - a)))
    .map((c) => c.toString(16).padStart(2, '0'))
    .join('')}`;
};

test('generated Dart and CSS are up to date with the JSON', () => {
  assert.equal(readFileSync(paths.dart, 'utf8').replaceAll('\r\n', '\n'), dart(tokens));
  assert.equal(readFileSync(paths.css, 'utf8').replaceAll('\r\n', '\n'), css(tokens));
});

test('light and dark define the same roles in valid colours', () => {
  assert.doesNotThrow(() => validate(tokens));
  const broken = structuredClone(tokens);
  delete broken.color.dark.text3;
  assert.throws(() => validate(broken), /dark\.text3/);
  assert.throws(() => parseHex('#12345'), /Bad colour/);
});

test('text roles meet WCAG AA on every surface, in both modes', () => {
  for (const mode of ['light', 'dark']) {
    const c = tokens.color[mode];
    for (const surface of ['bg', 'surface', 'surface2']) {
      for (const text of ['text', 'text2', 'text3']) {
        const ratio = contrast(c[text], c[surface]);
        assert.ok(ratio >= 4.5, `${mode} ${text} on ${surface}: ${ratio.toFixed(2)}`);
      }
      const soft = contrast(c.onPrimarySoft, over(c.primarySoft, c[surface]));
      assert.ok(soft >= 4.5, `${mode} onPrimarySoft on ${surface}: ${soft.toFixed(2)}`);
    }
    assert.ok(contrast(c.onPrimary, c.primary) >= 4.5, `${mode} onPrimary on primary`);
  }
});

test('CSS names are kebab-case and alpha is kept', () => {
  const out = css(tokens);
  assert.match(out, /--sovo-on-primary-soft: #1d4ed8;/);
  assert.match(out, /--sovo-elevated-shadow: #2138821f;/);
  assert.match(out, /:root\[data-theme="dark"\] \{[^}]*--sovo-bg: #080d1a;/);
  assert.match(out, /--sovo-space-4: 16px;/);
  assert.match(out, /--sovo-motion-normal: 200ms;/);
  assert.match(dart(tokens), /static const elevatedShadow = Color\(0x1F213882\);/);
});
