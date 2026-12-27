import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {stripTypeScriptTypes} from 'node:module';

async function load() {
  const text=await readFile(new URL('../entry/src/main/ets/services/WrongQuestionImageTransform.ets',import.meta.url),'utf8').catch(e=>{if(e.code==='ENOENT')return '';throw e;});
  return import('data:text/javascript;base64,'+Buffer.from(stripTypeScriptTypes(text,{mode:'transform'})).toString('base64'));
}

test('successive pan, pinch and rotation gestures accumulate independently',async()=>{
  const api=await load();assert.equal(typeof api.WrongQuestionImageTransform,'function');
  const image=new api.WrongQuestionImageTransform();
  image.beginPan();image.pan(30,-20);image.endGesture(100);
  image.beginPan();image.pan(12,8);image.endGesture(200);
  image.beginPinch();image.pinch(2);image.endGesture(300);
  image.beginRotation();image.rotate(45);image.endGesture(300);
  image.beginPinch();image.beginRotation();image.pinch(1.5);image.rotate(-15);image.endGesture(400);image.endGesture(400);
  assert.deepEqual(image.snapshot(),{scale:3,rotation:30,x:42,y:-12});
});

test('image transforms reject invalid values and constrain magnification',async()=>{
  const api=await load();assert.equal(typeof api.WrongQuestionImageTransform,'function');
  const image=new api.WrongQuestionImageTransform();
  image.beginPinch();image.pinch(100);assert.equal(image.snapshot().scale,8);
  image.beginPinch();image.pinch(0.001);assert.equal(image.snapshot().scale,0.25);
  image.pinch(Number.NaN);image.rotate(Infinity);image.pan(Infinity,1);
  assert.deepEqual(image.snapshot(),{scale:0.25,rotation:0,x:0,y:0});
});

test('drag and multi-touch never close the viewer; a later single tap closes it',async()=>{
  const api=await load();assert.equal(typeof api.WrongQuestionImageTransform,'function');
  const image=new api.WrongQuestionImageTransform();
  assert.equal(image.canCloseOnTap(1,0),true);
  image.beginPan();image.pan(24,0);
  assert.equal(image.canCloseOnTap(1,100),false);
  image.endGesture(100);
  assert.equal(image.canCloseOnTap(1,101),false);
  assert.equal(image.canCloseOnTap(2,500),false);
  assert.equal(image.canCloseOnTap(1,500),true);
  image.beginPinch();image.beginRotation();image.endGesture(600);
  assert.equal(image.canCloseOnTap(1,1000),false);
  image.endGesture(1000);
  assert.equal(image.canCloseOnTap(1,1300),true);
});
