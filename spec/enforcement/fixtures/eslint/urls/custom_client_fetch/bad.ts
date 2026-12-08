declare const api: { fetch: (path: string) => void };

export function load(id: string): void {
  const path = `/orders/${id}`;
  api.fetch(path);
}
