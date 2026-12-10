import type { ReactNode } from "react";

import i18next from "i18next";
import { createContext, useContext, useMemo } from "react";
import { I18nProvider as AriaI18nProvider } from "react-aria-components";

import { calendarFor } from "./formatters";
import { catalogs } from "./internal/catalogs.generated";

type Catalog = Record<string, unknown>;
type Translate = (key: string, options?: Record<string, unknown>) => string;

type LocaleContextValue = {
  locale: string;
  calendar: string;
  timeZone: string;
  t: Translate;
};

function lookup(catalog: Catalog, key: string): string | undefined {
  const value = key.split(".").reduce<unknown>((node, part) => {
    if (node && typeof node === "object" && part in node) {
      return (node as Record<string, unknown>)[part];
    }
    return undefined;
  }, catalog);

  return typeof value === "string" ? value : undefined;
}

function interpolate(template: string, options?: Record<string, unknown>): string {
  return template.replace(/\{\{(\w+)\}\}/g, (_match, name: string) =>
    String(options?.[name] ?? ""),
  );
}

// An initialized app bundle may carry a locale the design system does not ship
// (for example an adopter's `fr`); prefer it, then fall back to the generated
// catalog map so a widget test without the app bootstrap still gets the
// provider's language (CT-08, FE-11, FE-14).
function fromI18next(
  locale: string,
  key: string,
  options?: Record<string, unknown>,
): string | undefined {
  if (!i18next.isInitialized) return undefined;

  for (const candidate of [locale, locale.split("-")[0]]) {
    if (!i18next.hasResourceBundle(candidate, "design_system")) continue;
    const value = i18next.t(key, { ns: "design_system", lng: candidate, ...options });
    if (typeof value === "string" && value !== key) return value;
  }

  return undefined;
}

function translator(locale: string): Translate {
  const language = locale.split("-")[0];

  return (key, options) => {
    const translated = fromI18next(locale, key, options);
    if (translated !== undefined) return translated;

    // The generated map holds one entry per configured locale; a regional
    // locale reads its base language's catalog, and a locale the app has not
    // configured shows the key instead of another language's copy (CT-08).
    const catalog = catalogs[locale] ?? catalogs[language];
    const template = (catalog && lookup(catalog, key)) ?? key;
    return interpolate(template, options);
  };
}

const LocaleContext = createContext<LocaleContextValue>({
  locale: "en",
  calendar: calendarFor("en"),
  timeZone: "UTC",
  t: translator("en"),
});

export function I18nProvider({
  locale,
  timeZone,
  children,
}: {
  locale: string;
  timeZone: string;
  children: ReactNode;
}) {
  const calendar = calendarFor(locale);
  const t = useMemo(() => translator(locale), [locale]);

  return (
    <AriaI18nProvider locale={calendar}>
      <LocaleContext.Provider value={{ locale, calendar, timeZone, t }}>
        {children}
      </LocaleContext.Provider>
    </AriaI18nProvider>
  );
}

export function useLocale(): LocaleContextValue {
  return useContext(LocaleContext);
}
