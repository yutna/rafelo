import * as i18n from "@design_system/i18n";

export function label(n: number): string {
  return i18n.t("/orders/" + n);
}
