export function report(href: string, locale: string): void {
  void new URL(href, `./${locale}/`);
}
