import { useReactTable } from "@tanstack/react-table";

export function Widget(): React.JSX.Element {
  const table = useReactTable({});
  return <div>{String(table)}</div>;
}
