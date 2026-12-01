export function assetHref(name: string): string {
  return new URL(`./assets/${name}.svg`, import.meta.url).href;
}
