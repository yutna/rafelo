import { default as React } from "react";

export function Widget() {
  const [count] = React.useState(0);
  return <div>{count}</div>;
}
