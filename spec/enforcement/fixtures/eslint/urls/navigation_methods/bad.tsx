import { router } from "@inertiajs/react";

export function navigate(): void {
  router.push("/orders");
  router.replace("/orders");
  location.assign("/orders");
  location.replace("/orders");
  history.pushState(null, "", "/orders");
  history.replaceState(null, "", "/orders");
}
