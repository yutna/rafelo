export function report(): void {
  void window["fetch"]("/orders");
}
