const router = { visit: (path: string): void => void path };

export function go(href: string): void {
  router.visit(href);
  location.href = href;
  history.pushState({}, "", href);
}
