declare const assets: Cache;

export class Loader {
  cache: Cache;

  load(id: string): void {
    void this.cache.fetch(`/assets/${id}`);
  }
}

export function loadAssets(id: string): void {
  void assets.fetch(`/assets/${id}`);
}
