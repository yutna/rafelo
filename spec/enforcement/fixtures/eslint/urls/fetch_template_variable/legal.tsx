export function report(href: string): void {
  void fetch(`${href}`);
}
