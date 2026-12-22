import { useMemo } from "react";

export function Widget({ a }: { a: number }): React.JSX.Element {
  const factory = (): number => a + 1;
  const value = useMemo(factory, [a]);
  return <div>{value}</div>;
}
