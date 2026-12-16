import { defineRouteMiddleware } from "@astrojs/starlight/route-data";

export const onRequest = defineRouteMiddleware(async (context, next) => {
  try {
    const route = context.locals.starlightRoute;
    if (route) {
      (route as { toc?: unknown }).toc = undefined;
    }
  } catch {
    // Non-Starlight pages (the landing page and 404) have no route data.
  }
  return next();
});
