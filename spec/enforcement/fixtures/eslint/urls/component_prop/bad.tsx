function Link({ to, children }: { to: string; children: string }): React.JSX.Element {
  return <a href={to}>{children}</a>;
}

export function OrderLink({ id, label }: { id: string; label: string }): React.JSX.Element {
  return <Link to={`/orders/${id}`}>{label}</Link>;
}
