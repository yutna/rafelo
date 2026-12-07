declare const form: {
  get: (url: string) => void;
  post: (url: string) => void;
  put: (url: string) => void;
  patch: (url: string) => void;
  delete: (url: string) => void;
};

export function submit(): void {
  form.get("/orders");
  form.post("/orders");
  form.put("/orders/1");
  form.patch("/orders/1");
  form.delete("/orders/1");
}
