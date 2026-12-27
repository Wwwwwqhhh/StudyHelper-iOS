export function collectionProbe() {
  const edges=new Set();edges.add(['__start__','model']);
  const waiting=[];
  return JSON.stringify({from:Array.from(edges),spread:[...edges],merged:[...edges,...waiting],
    setFrom:Array.from(new Set([...edges,...waiting])),concat:Array.from(edges).concat(waiting)});
}
