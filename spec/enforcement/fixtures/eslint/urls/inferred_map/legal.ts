interface Row {
  path: string;
}

export function clean(items: Row[]): string[] {
  return items.map((row) => row.path.replace(`/orders/${1}`, ""));
}
