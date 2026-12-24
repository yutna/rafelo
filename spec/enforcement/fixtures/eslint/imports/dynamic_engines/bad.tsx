export async function load(): Promise<unknown> {
  await import("@engines/example_orders/public");
  return import(`@engines/example_orders/public`);
}
