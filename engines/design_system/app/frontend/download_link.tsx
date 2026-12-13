import type { ReactNode } from "react";

import type { Href } from "./safe_url";

import { isSafeUrl } from "./safe_url";

type DownloadLinkProps = {
  testId: string;
  href: Href;
  children: ReactNode;
  download?: string;
  className?: string;
};

// BE-18: a download is a plain link, not an Inertia visit. The href is the
// authorized download action; the signed URL is created when it answers 303.
export function DownloadLink({ testId, href, children, download, className }: DownloadLinkProps) {
  const classes = ["font-medium text-primary underline underline-offset-2", className]
    .filter(Boolean)
    .join(" ");

  if (!isSafeUrl(href)) {
    return (
      <span data-testid={testId} className={className}>
        {children}
      </span>
    );
  }

  return (
    <a data-testid={testId} href={href} download={download} className={classes}>
      {children}
    </a>
  );
}
