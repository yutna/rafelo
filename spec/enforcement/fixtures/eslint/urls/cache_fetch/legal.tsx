declare const cache: { fetch: (path: string) => Promise<Response> };

export function load(): void {
  void cache.fetch("/index.html");
  void cache.fetch(`/index-${1}.html`);
}
