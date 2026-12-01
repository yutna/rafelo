const host = "tracking.example";

export function report(): void {
  void fetch("https://" + host);
}
