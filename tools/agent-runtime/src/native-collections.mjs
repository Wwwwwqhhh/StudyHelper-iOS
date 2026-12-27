// Some Ark engines misconstruct Set(iterable) for arrays of edge tuples. Keep
// this workaround inside the generated framework bundle; do not replace the
// application's global Set. Empty native construction plus add preserves items.
const NativeSet = globalThis.Set;
export class Set extends NativeSet {
  constructor(values) {
    super();
    if (values !== undefined && values !== null) {
      for (const value of values) this.add(value);
    }
  }
}
