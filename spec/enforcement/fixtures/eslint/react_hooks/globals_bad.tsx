let count = 0;

export function Widget(): React.JSX.Element {
  count += 1;
  return <div>{count}</div>;
}
