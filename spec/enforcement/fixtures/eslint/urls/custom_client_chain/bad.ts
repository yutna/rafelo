declare const service: { valueOf: () => { replace: (path: string) => void } };

export function load(id: string): void {
  service.valueOf().replace(`/orders/${id}`);
}
