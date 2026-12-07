import { useMemo } from "react";
import { isTrashed } from "@atlastodo/todo-core";
import { useStore } from "../data/StoreProvider";

export interface StoreListOptions<T> {
  /**
   * Which store change signal re-derives the list. `"version"` (the default) re-derives on any
   * store change; `"revision"` re-derives only when this kind changes, so the result keeps its
   * identity across edits to other kinds — use it when consumers memoise on that identity (e.g. a
   * `byId` passed to memoised rows).
   */
  key?: "version" | "revision";
  /** Keep only entities matching this predicate, applied after mapping (e.g. a project scope). */
  where?: (entity: T) => boolean;
  /** Comparator applied last, in place on the freshly built array. */
  sort?: (a: T, b: T) => number;
  /** Extra memo dependencies for values the `where`/`sort` closures capture (e.g. a projectId). */
  deps?: readonly unknown[];
}

/**
 * The read skeleton shared by the per-kind store hooks: list a kind, drop trashed entities, map
 * each to its model, then optionally scope and sort.
 *
 * The store is a mutable external object, so the memo keys on a store change counter (`version`) or
 * this kind's `revision`, not on the values its closures read. That is why `react-hooks/exhaustive-deps`
 * is suppressed — once, here, instead of in every hook that reads the store this way.
 */
export function useStoreList<T>(
  kind: string,
  toEntity: (id: string, fields: Record<string, unknown>) => T,
  opts: StoreListOptions<T> = {},
): T[] {
  const { store, version } = useStore();
  const signal = opts.key === "revision" ? store.revision(kind) : version;
  const { where, sort, deps } = opts;
  return useMemo(
    () => {
      const out = store
        .list(kind)
        .filter((e) => !isTrashed(e.fields))
        .map((e) => toEntity(e.id, e.fields));
      const scoped = where ? out.filter(where) : out;
      if (sort) scoped.sort(sort);
      return scoped;
    },
    // oxlint-disable-next-line react-hooks/exhaustive-deps
    [store, signal, ...(deps ?? [])],
  );
}
