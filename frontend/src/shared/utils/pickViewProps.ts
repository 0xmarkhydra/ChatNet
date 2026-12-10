/** Select only the explicitly named fields of a controller for a view. */
export function pickViewProps<T, K extends keyof T>(owner: T, keys: readonly K[]): Pick<T, K> {
  const result = {} as Pick<T, K>;
  for (const key of keys) result[key] = owner[key];
  return result;
}
