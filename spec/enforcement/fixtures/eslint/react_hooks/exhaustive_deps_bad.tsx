import { useMemo } from "react";

export function Widget({ a, b }: { a: number; b: number }): React.JSX.Element {
  const value = useMemo(() => a + b, [a]);
  return <div>{value + Date.now()}</div>;
}
