interface Row {
  path: string;
}

export const render = (row: Row): string => `/home/${row.path}`;

export function List({ items }: { items: Row[] }): React.JSX.Element {
  return <ul>{items.map(render)}</ul>;
}
