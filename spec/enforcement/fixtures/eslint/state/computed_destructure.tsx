import * as React from "react";

export function Widget() {
  const { [`useState`]: useLocalState } = React;
  const { ["useReducer"]: useLocalReducer } = React;
  const [count] = useLocalState(0);
  const [reduced] = useLocalReducer((value: number) => value, 0);
  return <div>{`${count}${reduced}`}</div>;
}
