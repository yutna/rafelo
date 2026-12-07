import { useForm } from "@inertiajs/react";

export function submit(): void {
  const form = useForm({});
  form.submit("post", "/orders");
}
