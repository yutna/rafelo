import type { ReactNode } from "react";

import { useUiState } from "@core/lib/use_ui_state";
import { ErrorBoundary } from "@design_system/error_boundary";
import { router } from "@inertiajs/react";
import { useEffect } from "react";
import { z } from "zod";

import { localeHomeHref } from "./home_href";
import { t } from "./i18n";
import { reportClientError } from "./report_client_error";

const traceSchema = z.object({ requestId: z.string(), traceId: z.string() });

type BoundaryPage = {
  pageUrl: string;
  homeHref: string;
  requestId?: string;
  traceId?: string;
};

function traceIds(trace: unknown): Pick<BoundaryPage, "requestId" | "traceId"> {
  const parsed = traceSchema.safeParse(trace);
  return parsed.success ? { requestId: parsed.data.requestId, traceId: parsed.data.traceId } : {};
}

export function RootBoundary({
  children,
  pageUrl,
  trace,
  homeHref,
}: {
  children: ReactNode;
  pageUrl: string;
  trace?: unknown;
  homeHref: string;
}) {
  const [visited, setVisited] = useUiState<{ page: BoundaryPage | null }>({ page: null });

  // The root boundary wraps Inertia's App, so it cannot read the live page
  // through the hook the layouts use. Follow
  // completed visits instead: the last-resort home link, reset key and trace
  // must belong to the page the viewer is on now, not the first one (FE-15,
  // FE-18). Only plain values are stored, never the page's props (FE-04).
  useEffect(
    () =>
      router.on("navigate", (event) => {
        if (event.detail.type === "initial") return;
        const page = event.detail.page;
        setVisited({
          page: {
            pageUrl: page.url,
            homeHref: localeHomeHref(page.props),
            ...traceIds(page.props.trace),
          },
        });
      }),
    [setVisited],
  );

  const current = visited.page ?? {
    pageUrl,
    homeHref,
    ...traceIds(trace),
  };

  return (
    <ErrorBoundary
      testId="app.root_error"
      title={t("app:errors.page_title")}
      homeLabel={t("app:errors.go_home")}
      retryLabel={t("app:errors.retry")}
      homeHref={current.homeHref}
      resetKey={current.pageUrl}
      requestId={current.requestId}
      traceId={current.traceId}
      reporter={reportClientError}
    >
      {children}
    </ErrorBoundary>
  );
}
