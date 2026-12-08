export function Paths({ items }: { items: string[] }): React.JSX.Element {
  return (
    <ul>
      {items.map(function (item) {
        return `/home/${item}`;
      })}
    </ul>
  );
}
