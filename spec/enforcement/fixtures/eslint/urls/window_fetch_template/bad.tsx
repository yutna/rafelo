const id = "1";

export function report(): void {
  void window.fetch(`/orders/${id}`);
}
