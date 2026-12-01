export function report(href: string | undefined): void {
  void fetch(href ?? "/orders");
}
