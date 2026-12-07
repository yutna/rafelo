declare const customer: { location: string; record: { location: { href: string } } };

export function move(): void {
  customer.location = "https://acme.test/warehouse";
  customer.record.location.href = "/orders";
}
