import React from "react";

const key = "useState";

export function Widget() {
  const [count] = React[`use${"State"}`](0);
  const [other] = React[key](0);
  const { [key]: useLocalState } = React;
  const [third] = useLocalState(0);
  return <div>{`${count}${other}${third}`}</div>;
}
