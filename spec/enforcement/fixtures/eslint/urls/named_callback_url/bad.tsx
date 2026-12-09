interface Row {
  path: string;
}

function render(row: Row): string {
  return `/home/${row.path}`;
}

export function List({ items }: { items: Row[] }): React.JSX.Element {
  return (
    <div>
      <ul>{items.map(render)}</ul>
      <img src={items.map(render)[0]} alt="" />
    </div>
  );
}
