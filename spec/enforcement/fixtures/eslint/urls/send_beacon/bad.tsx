export function report(): void {
  navigator.sendBeacon("/events");
}
