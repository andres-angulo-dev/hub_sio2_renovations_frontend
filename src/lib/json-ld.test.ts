// Unit tests for lib/json-ld.ts — run with: npx tsx --test src/lib/json-ld.test.ts
// Uses Node.js built-in test runner (node --test) via tsx for TypeScript.

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { toJsonLd } from './json-ld';

// 1. A value containing "</script>" must not close the surrounding <script> tag.
test('toJsonLd escapes "</script>" inside a value', () => {
  const out = toJsonLd({ answer: 'Voir </script><script>alert(1)</script>' });
  assert.ok(!out.includes('</script>'), 'raw </script> must not appear in the output');
  assert.ok(!out.includes('<'), 'no raw "<" may remain');
});

// 2. Escaping must not change the data search engines read back.
test('toJsonLd output parses back to the exact same data', () => {
  const data = {
    '@context': 'https://schema.org',
    '@type': 'FAQPage',
    mainEntity: [{ name: 'Prix < 5000 € ?', text: 'a <b>gras</b> </script> & "guillemets"' }],
    count: 3,
    nested: { ok: true, empty: null },
  };
  assert.deepEqual(JSON.parse(toJsonLd(data)), data);
});

// 3. French accents and typographic apostrophes are kept as-is (not mangled).
test('toJsonLd keeps French text intact', () => {
  const text = "Rénovation d’appartement à Paris : côté cuisine, l'été — 2026";
  const out = toJsonLd({ name: text });
  assert.ok(out.includes(text), 'French text must appear unchanged in the output');
});

// 4. Data without "<" is serialised exactly like before (no visible change on pages).
test('toJsonLd equals JSON.stringify when there is nothing to escape', () => {
  const data = { '@type': 'Article', headline: 'Changer ses fenêtres', datePublished: '2026-12-08' };
  assert.equal(toJsonLd(data), JSON.stringify(data));
});
