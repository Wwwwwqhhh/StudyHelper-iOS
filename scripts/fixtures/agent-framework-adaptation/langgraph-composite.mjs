import { StateGraph, Annotation, START, END } from '@langchain/langgraph/web';
export async function probe(nativeQuery) {
  const state=Annotation.Root({calls:Annotation(),next:Annotation(),results:Annotation(),executed:Annotation(),answer:Annotation()});
  const graph=new StateGraph(state)
    .addNode('model',async s=>{
      if(s.calls>=1 && s.results.query_schedule!=='math-course') throw Error('Schedule feedback missing');
      if(s.calls>=2 && s.results.query_homework!=='algebra-task') throw Error('Homework feedback missing');
      if(s.calls>2) throw Error('Unexpected model call');
      return {calls:s.calls+1,next:s.calls===0?'query_schedule':s.calls===1?'query_homework':'',answer:s.calls===2?'combined-plan':''};
    })
    .addNode('tools',async s=>{
      if(!['query_schedule','query_homework'].includes(s.next)) throw Error('Unknown tool');
      return {results:{...s.results,[s.next]:nativeQuery(s.next)},executed:[...s.executed,s.next]};
    })
    .addEdge(START,'model').addConditionalEdges('model',s=>s.next?'tools':END).addEdge('tools','model').compile();
  const result=await graph.invoke({calls:0,next:'',results:{},executed:[],answer:''},{recursionLimit:8});
  if(result.calls!==3 || result.executed.join(',')!=='query_schedule,query_homework' || result.answer!=='combined-plan') throw Error('Composite assertion failed');
  return {status:'pass',tools:result.executed,modelCalls:result.calls,finalOutput:result.answer,feedbackVerified:true};
}
