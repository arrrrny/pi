// Plain JSON compared without text (AGENTS.md: never compare values by serializing them): whether a value read from
// plugin code is equal to one read before. Values are plain data, immutable by convention (the owner's rules of the
// hot-path pass: plain objects and arrays, data properties only, nothing a JSON text cannot hold).

/**
 * Whether `value` is the plain JSON `kept` is (a value read before), as their canonical JSON texts were the same: object keys in any order,
 * `-0` as `0`, a field that is missing other than one that is `undefined`. `skip` names a key of the outer objects left
 * out of both. Walks with an explicit stack, not the call stack, so a value nested thousands deep compares without
 * overflowing; the stack holds only the pairs still to visit, so a shallow comparison allocates a handful of slots.
 */
export function sameJson(kept: unknown, value: unknown, skip?: string): boolean {
	const pending: unknown[] = [kept, value];
	while (pending.length > 0) {
		const right = pending.pop();
		const left = pending.pop();
		if (left === right) continue;
		if (typeof left !== "object" || left === null || typeof right !== "object" || right === null) return false;
		if (Array.isArray(left)) {
			if (!Array.isArray(right) || left.length !== right.length) return false;
			// Indexed: a for-of allocates an iterator per list.
			for (let index = 0; index < left.length; index++) pending.push(left[index], right[index]);
			continue;
		}
		if (Array.isArray(right)) return false;
		const leftObject = left as { readonly [key: string]: unknown };
		const rightObject = right as { readonly [key: string]: unknown };
		let keys = 0;
		// for-in: `Object.keys` allocates its list. Own keys only: a `__proto__` key is a key.
		for (const key in rightObject) {
			if (key === skip) continue;
			if (!Object.hasOwn(leftObject, key)) return false;
			pending.push(leftObject[key], rightObject[key]);
			keys++;
		}
		for (const key in leftObject) if (key !== skip) keys--;
		if (keys !== 0) return false;
	}
	return true;
}
