import { sharedPropsSchema } from "@core/contracts/page_props.schema";

const appSchema = sharedPropsSchema.shape.app;

// The last-resort home link is the Rails-built home href for the current
// locale. `localeHrefs` is the locale switcher's list (the current page in
// every locale), never a home target. Only `app` is read, so a malformed
// `nav`, `trace` or `auth` cannot send the viewer to the default locale; when
// even `app` is unavailable, "/" is the only safe fallback and the locale
// middleware redirects it.
export function localeHomeHref(props: unknown): string {
  const app =
    typeof props === "object" && props !== null
      ? appSchema.safeParse((props as { app?: unknown }).app)
      : undefined;
  if (!app?.success) return "/";

  return app.data.homeHref;
}
