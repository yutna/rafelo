export class Client {
  cache = { fetch: (path: string): void => void path };

  load(id: string): void {
    this.cache.fetch(`/orders/${id}`);
  }
}
