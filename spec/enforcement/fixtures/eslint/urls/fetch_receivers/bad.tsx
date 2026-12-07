export function report(id: string): void {
  void globalThis.fetch("/orders");
  void self.fetch(`/orders/${id}`);
}
