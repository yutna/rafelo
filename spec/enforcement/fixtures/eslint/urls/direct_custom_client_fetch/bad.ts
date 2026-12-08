declare const api: { fetch: (path: string) => void };

export function load(id: string): void {
  api.fetch(`/en/orders/${id}`);
}
