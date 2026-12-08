declare const cache: { match: (path: string) => void };

export function load(id: string): void {
  cache.match(`/orders/${id}`);
}
