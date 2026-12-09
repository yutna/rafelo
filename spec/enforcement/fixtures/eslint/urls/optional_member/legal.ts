interface Row {
  path: string;
}

export function clean(row: Row | undefined): string {
  return row?.path.replace(`/orders/${1}`, "") ?? "";
}
