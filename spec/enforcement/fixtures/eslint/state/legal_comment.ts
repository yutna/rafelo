// Local state goes through useUiState, never useState (FE-04).
export function usePeriod(initial: { from: string; to: string }) {
  const getDateRangeKey = () => `${initial.from}..${initial.to}`;
  return { getDateRangeKey };
}
