// Run with node --test qa/harmony/button-content.test.cjs.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../packages/folia-stage/node_modules/typescript');
const root = path.resolve(__dirname, '../../apps/harmony/entry/src/main/ets');

// Scan tokens so a nested if, a modifier object or braces in a comment
// cannot make a sibling Image look like part of the button.
function* circles(source) {
  const scanner = ts.createScanner(ts.ScriptTarget.Latest, true, ts.LanguageVariant.Standard, source);
  const k = ts.SyntaxKind;
  for (const match of source.matchAll(/\bButton\s*\(\s*\{[^{}]*\btype\s*:\s*ButtonType\.Circle[^{}]*\}\s*\)\s*\{/g)) {
    const start = match.index + match[0].length;
    scanner.setTextPos(start);
    let depth = 1;
    while (depth) {
      const token = scanner.scan();
      assert.notEqual(token, k.EndOfFileToken, 'Unclosed button content');
      if (token === k.OpenBraceToken) depth++;
      if (token === k.CloseBraceToken) depth--;
    }
    yield { body: source.slice(start, scanner.getTokenPos()), line: source.slice(0, start).split('\n').length };
  }
}

test('Harmony circular buttons own their visible content', t => {
  let count = 0;
  for (const file of fs.readdirSync(root, { recursive: true }).filter(f => f.endsWith('.ets'))) {
    const code = fs.readFileSync(path.join(root, file), 'utf8');
    for (const { body, line } of circles(code)) {
      assert.match(body, /\b(?:Image|SymbolGlyph|Text|this\.glyph)\s*\(/, file + ':' + line);
      count++;
    }
  }
  assert.ok(count > 0);
  t.diagnostic('Checked ' + count + ' circular button definitions');
});

test('both heart states are inside the moving button and the filled SVG keeps its colors', () => {
  const source = fs.readFileSync(path.join(root, 'pages/Index.ets'), 'utf8');
  const roam = source.split('struct RoamLikeBall {')[1].split('@Component')[0];
  const [button] = circles(roam);
  assert.match(button.body, /app\.media\.ic_heart_fill'/);
  assert.match(button.body, /app\.media\.ic_heart'[\s\S]*\.fillColor\(TEXT\)/);
  assert.doesNotMatch(button.body.split('else')[0], /\.fillColor\(/);
  assert.doesNotMatch(button.body, /\.scale\(|\.translate\(/);
  assert.match(roam, /HdsExquisiteCircle\(\{[^}]*tint:\s*!this\.liked\b/);
  assert.match(source, /@State\s+private likedStorageRev:/);
  assert.match(source, /RoamLikeBall\(\{\s*liked: this\.liked\(this\.selected\)/);
});
