import { useForm } from "@inertiajs/react";

const { post } = useForm({});

export function submit(): void {
  post("/orders");
}
