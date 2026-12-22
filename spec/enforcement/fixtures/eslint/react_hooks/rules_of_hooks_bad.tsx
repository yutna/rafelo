import { useMemo } from "react";

export function Widget({ flag }: { flag: boolean }): React.JSX.Element {
  if (flag) {
    useMemo(() => 1, []);
  }
  return <div />;
}
