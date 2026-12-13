import React from "react";

export function Widget() {
  const [count] = React["useState"](0);
  const [reduced] = React[`useReducer`]((value: number) => value, 0);
  return <div>{`${count}${reduced}`}</div>;
}
