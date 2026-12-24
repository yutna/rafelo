declare const id: string;

export function load(): void {
  void fetch("/orders", { body: JSON.stringify({ next: "/invoices/" + id }) });
}
