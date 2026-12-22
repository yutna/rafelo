import { useState } from "react";

export function Widget(): React.JSX.Element {
  const [value, setValue] = useState(0);
  setValue(1);
  return <div>{value}</div>;
}
