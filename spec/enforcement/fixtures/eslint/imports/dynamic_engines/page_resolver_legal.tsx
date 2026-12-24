export function load(): Promise<unknown> {
  return import("@engines/example_orders/public");
}
