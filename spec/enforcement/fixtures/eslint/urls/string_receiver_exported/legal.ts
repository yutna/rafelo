export interface Row {
  path: string;
}

export type RowAlias = { path: string };

export function cleanRow(row: Row): string {
  return row.path.replace(`/orders/${1}`, "");
}

export function cleanAlias(row: RowAlias): string {
  return row.path.replace(`/orders/${1}`, "");
}
