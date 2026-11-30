export function report(href: string): void {
  void fetch(new URL(href, window.location.origin));
}
