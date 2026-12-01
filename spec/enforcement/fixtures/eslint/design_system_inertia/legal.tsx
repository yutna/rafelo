import { Deferred, Link } from "@inertiajs/react";

export function Widget({ href, label }: { href: string; label: string }) {
  return (
    <Deferred data="orders">
      <Link href={href}>{label}</Link>
    </Deferred>
  );
}
