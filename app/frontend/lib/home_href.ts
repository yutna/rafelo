import { sharedPropsSchema } from "@core/contracts/page_props.schema";

// The last-resort home link is the Rails-built home href for the current
// locale. `localeHrefs` is the locale switcher's list (the current page in
// every locale), never a home target. When even the shared props are
// unavailable, "/" is the only safe fallback: the boundary exists for
// responses whose props did not arrive, and the locale middleware redirects
// the unprefixed root.
export function localeHomeHref(props: unknown): string {
  const shared = sharedPropsSchema.safeParse(props);
  if (!shared.success) return "/";

  return shared.data.app.homeHref;
}
