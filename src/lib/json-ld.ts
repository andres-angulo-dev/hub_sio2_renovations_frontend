// src/lib/json-ld.ts
// Serialises structured data (schema.org JSON-LD) for a
// <script type="application/ld+json"> tag.
//
// SECURITY: JSON.stringify alone is not safe inside a <script> tag. A value
// containing "</script>" (e.g. an FAQ answer from an article's front matter)
// would close the tag early: the rest of the page breaks and an attacker who
// controls the text could inject HTML. Escaping every "<" as the JSON escape
// \u003c makes that impossible, and JSON.parse reads it back as the same "<",
// so search engines see exactly the same data.

/**
 * Turn a JSON-LD object into a string safe to put inside a <script> tag.
 * @param data - the structured data object (any JSON-serialisable value)
 * @returns the JSON text, with every "<" escaped as \u003c
 */
export function toJsonLd(data: unknown): string {
  return JSON.stringify(data).replace(/</g, '\\u003c');
}
