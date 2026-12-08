export function load({ id }: { id: string }): void {
  const href = "/orders/" + id;
  void fetch(href.toString());
}
