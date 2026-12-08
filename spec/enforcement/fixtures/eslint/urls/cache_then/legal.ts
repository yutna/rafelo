export function prime(): void {
  void caches.open("v1").then((assets) => {
    void assets.fetch(`/assets/${1}`);
  });
}
