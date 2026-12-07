import { useForm } from "@inertiajs/react";

export function submit(): void {
  const signIn = useForm({});
  signIn.post("/orders");
}
