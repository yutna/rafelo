export function report(): void {
  void fetch(new URL("/orders", window.location.origin));
}
