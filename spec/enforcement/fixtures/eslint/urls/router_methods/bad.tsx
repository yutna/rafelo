import { router } from "@inertiajs/react";

export function navigate(): void {
  router.get("/orders");
  router.post("/orders");
  router.put("/orders/1");
  router.patch("/orders/1");
  router.delete("/orders/1");
}
