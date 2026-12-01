const id = "1";

export function report(): void {
  void fetch("/invoices/" + id);
}
