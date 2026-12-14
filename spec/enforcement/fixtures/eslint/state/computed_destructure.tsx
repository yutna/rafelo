import * as React from "react";

export function Widget() {
  const { [`useState`]: useLocalState } = React;
  const [count] = useLocalState(0);
  return <div>{count}</div>;
}
