import * as React from "react";

const fallback = null;
const { useState } = React;
const { useReducer: useLocalReducer } = React;
const { useOptimistic = fallback } = React;

export function Destructured() {
  const [count] = useState(0);
  const [reduced] = useLocalReducer((value: number) => value, 0);
  const [optimistic] = useOptimistic(null);
  return <div>{`${count}${reduced}${optimistic}`}</div>;
}
