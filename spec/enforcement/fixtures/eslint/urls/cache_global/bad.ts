declare global {
  interface Cache {
    fetch(path: string): Promise<Response>;
  }
}

declare const cache: Cache;

export function load(id: string): void {
  void cache.fetch(`/orders/${id}`);
}
