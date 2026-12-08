interface Base {
  path: string;
}

interface Row extends Base {
  id: string;
}

export function cleanRow(row: Row): string {
  return row.path.replace(`/orders/${1}`, "");
}
