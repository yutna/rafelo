import { useForm } from "@inertiajs/react";

export function submit(): void {
  const form = useForm({});
  form.get("/orders");
  form.post("/orders");
  form.put("/orders/1");
  form.patch("/orders/1");
  form.delete("/orders/1");
}
