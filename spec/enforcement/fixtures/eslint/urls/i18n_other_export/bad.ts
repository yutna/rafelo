import { localizedHref } from "@/lib/i18n";

export function load(id: string): string {
  return localizedHref(`/orders/${id}`);
}
