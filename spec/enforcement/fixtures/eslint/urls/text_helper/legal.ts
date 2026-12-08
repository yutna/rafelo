import { t } from "@design_system/i18n";

export function Count({ n }: { n: number }): string {
  return t("/" + n);
}
