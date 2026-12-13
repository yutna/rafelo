import * as R from "react";

export function Alias() {
  const [count] = R.useState(0);
  return <div>{count}</div>;
}
