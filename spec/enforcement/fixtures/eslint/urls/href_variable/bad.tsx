export function OrderLink({ id }: { id: string }): React.JSX.Element {
  const href = `/orders/${id}`;
  return <a href={href}>{id}</a>;
}
