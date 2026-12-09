import { sharedPropsSchema } from "@core/contracts/page_props.schema";

const homeHrefSchema = sharedPropsSchema.shape.app.shape.homeHref;

// The last-resort home link is the Rails-built home href for the current
// locale. `localeHrefs` is the locale switcher's list (the current page in
// every locale), never a home target. Only `app.homeHref` is parsed, so a
// malformed `nav`, `trace`, `auth`, or a sibling field inside `app` (a locale
// href or the sign-in href) cannot send the viewer to the default locale; when
// even `homeHref` is unavailable, "/" is the only safe fallback and the locale
// middleware redirects it.
export function localeHomeHref(props: unknown): string {
  const app =
    typeof props === "object" && props !== null ? (props as { app?: unknown }).app : undefined;
  if (typeof app !== "object" || app === null) return "/";

  const homeHref = homeHrefSchema.safeParse((app as { homeHref?: unknown }).homeHref);
  return homeHref.success ? homeHref.data : "/";
}
