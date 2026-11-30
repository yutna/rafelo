import type { ReactNode } from "react";

import { Link as InertiaLink } from "@inertiajs/react";

import type { Href } from "./safe_url";

import { isAppPath, isSafeUrl } from "./safe_url";

type LinkProps = {
  testId: string;
  href: Href;
  children: ReactNode;
  className?: string;
  ariaCurrent?: "page" | "true";
};

export function Link({ testId, href, children, className, ariaCurrent }: LinkProps) {
  if (!isSafeUrl(href)) {
    return (
      <span data-testid={testId} className={className}>
        {children}
      </span>
    );
  }

  if (!isAppPath(href)) {
    return (
      <a data-testid={testId} href={href} className={className} aria-current={ariaCurrent}>
        {children}
      </a>
    );
  }

  return (
    <InertiaLink data-testid={testId} href={href} className={className} aria-current={ariaCurrent}>
      {children}
    </InertiaLink>
  );
}
