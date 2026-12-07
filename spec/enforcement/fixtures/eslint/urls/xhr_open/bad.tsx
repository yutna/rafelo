declare const xhr: { open: (method: string, url: string) => void };

export function send(): void {
  xhr.open("GET", "/orders");
}
