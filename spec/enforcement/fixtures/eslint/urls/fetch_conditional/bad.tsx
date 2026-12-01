export function report(ready: boolean): void {
  void fetch(ready ? "/orders" : "/invoices");
}
