declare const cache: Cache;

export function load(): void {
  void cache.fetch("/index.html");
  void cache.fetch(`/index-${1}.html`);
}
