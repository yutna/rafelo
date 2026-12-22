import { useEffect, useState } from "react";

export function Widget(): React.JSX.Element {
  const [value, setValue] = useState(0);
  useEffect(() => {
    setValue(1);
  }, []);
  return <div>{value}</div>;
}
