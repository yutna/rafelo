export function OrdersLink({ id, label }: { id: string; label: string }) {
  return <a href={`/orders/${id}`}>{label}</a>;
}
