import { useCallback, useEffect, useMemo, useRef } from "react";

function format(value: number): string {
  return String(value);
}

export function Widget({ a }: { a: number }): React.JSX.Element {
  const doubled = useMemo(() => a * 2, [a]);
  const ref = useRef<HTMLDivElement>(null);
  useEffect(() => {
    ref.current?.focus();
  }, []);
  const callback = useCallback(() => format(doubled), [doubled]);
  return <div ref={ref}>{callback()}</div>;
}
