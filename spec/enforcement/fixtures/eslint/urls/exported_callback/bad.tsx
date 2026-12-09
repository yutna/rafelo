interface Row {
  path: string;
}

export function render(row: Row): string {
  return `/home/${row.path}`;
}

export function List({ items }: { items: Row[] }): React.JSX.Element {
  return <ul>{items.map(render)}</ul>;
}
