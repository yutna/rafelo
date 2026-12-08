declare const cache: { fetch: (path: string) => void };

export function load(id: string): void {
  cache.fetch(`/orders/${id}`);
}
