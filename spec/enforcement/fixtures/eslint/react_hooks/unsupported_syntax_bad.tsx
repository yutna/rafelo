export function Widget(): React.JSX.Element {
  const value = eval("1") + Date.now();
  return <div>{value}</div>;
}
