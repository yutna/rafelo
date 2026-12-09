interface Row {
  path: string;
}

function render(row: Row): string {
  return `/home/${row.path}`;
}

export function Paths({ items }: { items: Row[] }): React.JSX.Element {
  return <ul>{items.map(render)}</ul>;
}
