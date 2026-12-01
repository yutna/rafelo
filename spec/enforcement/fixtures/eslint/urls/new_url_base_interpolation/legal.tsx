export function report(href: string, origin: string): void {
  void new URL(href, `${origin}/`);
}
