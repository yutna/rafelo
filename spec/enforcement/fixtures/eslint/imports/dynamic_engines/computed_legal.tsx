declare const moduleName: string;

export function load(): Promise<unknown> {
  return import(moduleName);
}
