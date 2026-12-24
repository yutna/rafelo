declare const href: string;
declare const id: string;

export function load(): void {
  void fetch(href, { body: JSON.stringify({ next: "/orders/" + id }) });
  void fetch(href, { body: "/orders/" + id });
  void fetch(href, { headers: { "X-Next": `/orders/${id}` } });
  const body = JSON.stringify({ next: "/orders/" + id });
  void body;
}
