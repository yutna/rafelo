import React from "react";

const useState = "x";

export function Widget() {
  const [count] = React[useState](0);
  const { [useState]: local } = React;
  return <div>{`${count}${typeof local}`}</div>;
}
