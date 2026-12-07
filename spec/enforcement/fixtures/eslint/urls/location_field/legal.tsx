declare const customer: { location: string; record: { location: { href: string } } };

export function move(): void {
  customer.location = "https://warehouse.test/a";
  customer.record.location.href = "/orders";
}
