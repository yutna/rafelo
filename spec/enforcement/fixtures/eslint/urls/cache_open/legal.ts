export async function open(name: string): Promise<void> {
  const assets = await caches.open(name);
  void assets.fetch(`/assets/${1}`);
}
