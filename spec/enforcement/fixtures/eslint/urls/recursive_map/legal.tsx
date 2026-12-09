interface Row {
  path: string;
  children: Row[];
}

export function Label({ rows }: { rows: Row[] }): React.JSX.Element {
  return <p>{rows.map(render)}</p>;
}

function render(row: Row): string {
  if (row.children.length === 0) return row.path;
  return `${row.path}: ${row.children.map(render).join(", ")}`;
}

export function List({ items }: { items: Row[] }): React.JSX.Element {
  return <ul>{items.map(render)}</ul>;
}
