export function Paths({ items }: { items: string[] }): React.JSX.Element {
  return <ul>{items.map((item) => `/home/${item}`)}</ul>;
}
