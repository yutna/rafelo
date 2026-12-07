const router = { visit: (path: string): void => void path };

export function go(): void {
  router.visit("/orders");
}
