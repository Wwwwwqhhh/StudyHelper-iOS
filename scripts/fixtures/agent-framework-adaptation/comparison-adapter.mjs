import { Headers } from 'headers-polyfill';
import { install as installBase } from './native-adapter.mjs';
import { ReadableStream, WritableStream, TransformStream } from 'web-streams-polyfill';
export function install() {
  installBase();
  if(typeof globalThis.AbortSignal.prototype.throwIfAborted!=='function') globalThis.AbortSignal.prototype.throwIfAborted=function(){if(this.aborted){const error=this.reason || new Error('The operation was aborted'); if(!this.reason) error.name='AbortError'; throw error;}}; if(typeof globalThis.Headers==='undefined') globalThis.Headers=Headers;
  for(const [key,value] of Object.entries({ReadableStream,WritableStream,TransformStream})) {
    if(typeof globalThis[key]==='undefined') globalThis[key]=value;
  }
}


