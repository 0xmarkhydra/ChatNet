import { expect, it, vi } from "vitest";
import { pickViewProps } from "./pickViewProps";

it("keeps selected values and callbacks by identity without leaking private controller state", () => {
  const onChange = vi.fn();
  const items = [{ id: 1 }];
  const owner = { items, onChange, optional: undefined, internalLocks: new Set(["locked"]) };
  const props = pickViewProps(owner, ["items", "onChange", "optional"] as const);
  expect(Object.keys(props)).toEqual(["items", "onChange", "optional"]);
  expect(props.items).toBe(items);
  expect(props.onChange).toBe(onChange);
  expect(props).not.toHaveProperty("internalLocks");
  props.onChange(1);
  expect(onChange).toHaveBeenCalledWith(1);
});
