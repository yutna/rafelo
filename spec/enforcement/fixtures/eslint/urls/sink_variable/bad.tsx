import { router } from "@inertiajs/react";

export function go(id: string): void {
  const href = `/orders/${id}`;
  router.visit(href);
}
