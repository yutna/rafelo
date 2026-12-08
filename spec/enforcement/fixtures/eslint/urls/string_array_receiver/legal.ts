export function clean(hrefs: string[], index: number): string {
  return hrefs.at(index)!.replace(`/en/${1}`, "");
}

export function cleanReadonly(hrefs: ReadonlyArray<string>): string {
  return hrefs.at(0)!.replace(`/en/${1}`, "");
}
