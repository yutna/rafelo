export function report(href: string, flag: boolean): void {
  void new URL(href, flag ? "https://a.example" : "https://b.example");
}
