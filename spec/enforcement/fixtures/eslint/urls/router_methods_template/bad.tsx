import { router } from "@inertiajs/react";

export function navigate(id: string): void {
  router.get(`/orders/${id}`);
}
