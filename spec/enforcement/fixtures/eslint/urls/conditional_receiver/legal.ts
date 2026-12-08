export function clean(value: string, ok: boolean): string {
  return (ok ? value : value).replace("/orders/" + 1, "");
}
