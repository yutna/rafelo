const locale = "en";

export function report(href: string): void {
  void new URL(href, `/${locale}/`);
}
