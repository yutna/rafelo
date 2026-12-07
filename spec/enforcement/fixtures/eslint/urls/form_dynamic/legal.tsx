import { useForm } from "@inertiajs/react";

export function Submit({ href }: { href: string }): null {
  const form = useForm({});
  void form.post(href);
  return null;
}
