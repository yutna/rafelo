export function clean(value: string | number): string {
  return value.replace(`/orders/${1}`, "");
}
