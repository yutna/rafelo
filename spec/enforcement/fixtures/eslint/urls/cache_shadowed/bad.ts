interface Cache {
  fetch: (path: string) => void;
}

declare const cache: Cache;
const caches = { fetch: (path: string) => void path };

export function load(id: string): void {
  cache.fetch(`/orders/${id}`);
  caches.fetch(`/orders/${id}`);
}
