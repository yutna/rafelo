export function OrdersLink({ href, label }: { href: string; label: string }) {
  return <a href={`${href}`}>{label}</a>;
}
