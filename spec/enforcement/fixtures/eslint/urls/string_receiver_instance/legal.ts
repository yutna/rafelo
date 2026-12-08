class Row {
  path = "/orders";

  clean(): string {
    return this.path.replace(`/orders/${1}`, "");
  }
}

export function cleanInstance(row: Row): string {
  return row.path.replace(`/orders/${1}`, "");
}
