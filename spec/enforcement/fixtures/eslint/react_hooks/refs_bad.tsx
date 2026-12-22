import { useRef } from "react";

export function Widget(): React.JSX.Element {
  const ref = useRef(0);
  ref.current += 1;
  return <div>{ref.current}</div>;
}
