import * as React from "react";

const { useReducer: useLocalReducer } = React;

export function Destructured() {
  const [count] = useLocalReducer((value: number) => value, 0);
  return <div>{count}</div>;
}
