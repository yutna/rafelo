import { router } from "@inertiajs/react";

export function go(href: string): void {
  router.get(href);
}
