import { sharedPropsSchema } from "@core/contracts/page_props.schema";

// The last-resort home link comes from the Rails-built locale hrefs in the
// shared props. When even those are unavailable, "/" is the only safe target:
// the boundary exists for responses whose props did not arrive.
export function localeHomeHref(props: unknown): string {
  const shared = sharedPropsSchema.safeParse(props);
  if (!shared.success) return "/";

  const { app } = shared.data;
  return app.localeHrefs.find((entry) => entry.locale === app.locale)?.href ?? app.signInHref;
}
