function t(path: string): string {
  return path;
}

export function load(id: string): string {
  return t(`/orders/${id}`);
}
