declare const href: string;
declare const id: string;

export function load(): void {
  void fetch(href, { body: JSON.stringify({ next: "/orders/" + id }) });
}
