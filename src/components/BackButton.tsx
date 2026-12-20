'use client';

import { useSyncExternalStore } from 'react';

// The browser history length never needs a live subscription here: it is read
// once per render, so the subscribe function does nothing.
function subscribe() {
  return () => {};
}

// True when there is a previous page in this tab's history.
function hasPreviousPage() {
  return window.history.length > 1;
}

// On the server (and during hydration) there is no history: render nothing,
// then React re-renders with the browser value. This avoids both a hydration
// mismatch and calling setState inside an effect.
function hasPreviousPageOnServer() {
  return false;
}

/**
 * "Retour" button that goes back in the browser history.
 * Rendered only when there is a page to go back to.
 */
export function BackButton() {
  const visible = useSyncExternalStore(subscribe, hasPreviousPage, hasPreviousPageOnServer);

  if (!visible) return null;

  return (
    <button
      onClick={() => window.history.back()}
      className="flex items-center gap-2 hover:opacity-70 transition-opacity"
      style={{ color: '#544435', fontSize: 14 }}
    >
      &larr; Retour
    </button>
  );
}
