interface Row {
  path: string;
}

export class CurrentPath {
  path = "/orders";

  clean(): string {
    return this.path.replace("/orders/" + 1, "");
  }
}

export function cleanRow(row: Row, value: string | undefined): string {
  const first = row.path.replace("/orders/" + 1, "");
  const second = value?.replace("/orders/" + 1, "");
  return first + second;
}

export function cleanNullable(value: string | null): string {
  return value?.replace("/orders/" + 1, "") ?? "";
}
