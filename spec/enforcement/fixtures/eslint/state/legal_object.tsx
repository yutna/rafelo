const carrier = {
  useState: (value: number) => [value] as const,
};

export function Widget() {
  const [count] = carrier.useState(0);
  return <div>{count}</div>;
}
