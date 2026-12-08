export function load(id: string): void {
  const href = "/orders/" + id;
  void fetch(href);
}
