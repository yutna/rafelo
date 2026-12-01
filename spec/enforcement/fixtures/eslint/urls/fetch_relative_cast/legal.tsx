export function report(): void {
  void fetch("./orders" as const);
}
