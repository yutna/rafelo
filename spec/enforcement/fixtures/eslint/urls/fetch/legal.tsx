export function report(): void {
  void fetch("/core/client_errors", { method: "POST" });
}
