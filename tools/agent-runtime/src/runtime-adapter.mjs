import clone from '@ungap/structured-clone';
import { Event, EventTarget } from 'event-target-shim';
import AbortController, { AbortSignal } from 'abort-controller/dist/abort-controller.mjs';
import { ReadableStream, WritableStream, TransformStream } from 'web-streams-polyfill';

const reasons=new WeakMap();
const abortError=()=>Object.assign(new Error('The operation was aborted'),{name:'AbortError'});
class NativeAbortController extends AbortController {
  abort(reason){if(this.signal.aborted)return;reasons.set(this.signal,reason===undefined?abortError():reason);super.abort();}
}
if(!Object.getOwnPropertyDescriptor(AbortSignal.prototype,'reason'))Object.defineProperty(AbortSignal.prototype,'reason',{get(){return reasons.get(this);}});
if(!AbortSignal.prototype.throwIfAborted)AbortSignal.prototype.throwIfAborted=function(){if(this.aborted)throw this.reason;};
class CustomEvent extends Event {constructor(type,options={}){super(type,options);this.detail=options.detail;}}

export function createNativeCrypto(fillBytes,randomUUID){
  return {randomUUID,getRandomValues(array){
    if(!ArrayBuffer.isView(array)||!/^\[object (?:Uint8Clamped|Uint8|Int8|Uint16|Int16|Uint32|Int32|BigUint64|BigInt64)Array\]$/.test(Object.prototype.toString.call(array)))throw new TypeError('Expected integer TypedArray');
    if(array.byteLength>65536)throw Object.assign(new Error('Random request exceeds 65536 bytes'),{name:'QuotaExceededError'});
    const bytes=new Uint8Array(array.buffer,array.byteOffset,array.byteLength);
    if(bytes.length)bytes.set(fillBytes(bytes.length));
    return array;
  }};
}
export function installRuntime(native){
  const values={structuredClone:clone,Event,EventTarget,CustomEvent,AbortController:NativeAbortController,AbortSignal,ReadableStream,WritableStream,TransformStream,
    TextEncoder:native.TextEncoder,TextDecoder:native.TextDecoder,URL:native.URL,URLSearchParams:native.URLSearchParams,
    crypto:createNativeCrypto(native.fillBytes,native.randomUUID),
    queueMicrotask:(callback)=>{if(typeof callback!=='function')throw new TypeError('Expected callback');Promise.resolve().then(callback).catch(error=>setTimeout(()=>{throw error;},0));}
  };
  for(const [key,value] of Object.entries(values))if(typeof globalThis[key]==='undefined'&&value!==undefined)globalThis[key]=value;
}
