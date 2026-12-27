import clone from '@ungap/structured-clone';
import { Event, EventTarget } from 'event-target-shim';
import AbortController, { AbortSignal } from 'abort-controller/dist/abort-controller.mjs';
class CustomEvent extends Event {
  constructor(type, options = {}) { super(type, options); this.detail = options.detail; }
}
export function install() {
  if (typeof globalThis.structuredClone === 'undefined') globalThis.structuredClone = clone;
  if (typeof globalThis.Event === 'undefined') globalThis.Event = Event;
  if (typeof globalThis.EventTarget === 'undefined') globalThis.EventTarget = EventTarget;
  if (typeof globalThis.CustomEvent === 'undefined') globalThis.CustomEvent = CustomEvent;
  if (typeof globalThis.AbortController === 'undefined') globalThis.AbortController = AbortController;
  if (typeof globalThis.AbortSignal === 'undefined') globalThis.AbortSignal = AbortSignal;
}

