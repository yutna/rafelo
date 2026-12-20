declare const downloadHref: string;

export function wire(link: HTMLAnchorElement, img: HTMLImageElement): void {
  link.href = downloadHref;
  img.src = downloadHref;
  link.setAttribute("href", downloadHref);
  link.setAttribute("HREF", downloadHref);
  const socket = new WebSocket(downloadHref);
  void socket;
}
