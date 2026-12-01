export function report(): void {
  void fetch(new Request("/orders"));
}
