declare const service: { replace: (path: string) => void };

export function load(id: string): void {
  service.replace(`/orders/${id}`);
}
