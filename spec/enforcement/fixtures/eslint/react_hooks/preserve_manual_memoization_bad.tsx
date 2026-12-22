import { useMemo } from "react";

export function Widget({ a, b }: { a: number; b: number }): React.JSX.Element {
  const x: number[] = [];
  const y: number[] = [];
  x.push(b);
  const result = useMemo(() => [Math.max(x[0] ?? 0, a)], [a, x]);
  y.push(3);
  return <div>{result[0] + y.length}</div>;
}
