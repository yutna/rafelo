export function Widget({ value }: { value: { n: number } }): React.JSX.Element {
  value.n = 2;
  return <div>{value.n}</div>;
}
