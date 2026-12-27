import { ToolLoopAgent, tool, jsonSchema } from 'ai';
import { MockLanguageModelV4 } from 'ai/test';
export async function probe(nativeQuery) {
  const executed=[]; let calls=0;
  const has=(prompt,name,text)=>prompt.some(m=>m.role==='tool' && m.content.some(p=>p.type==='tool-result' && p.toolName===name && JSON.stringify(p.output).includes(text)));
  const model=new MockLanguageModelV4({doGenerate:async(options)=>{
    const step=calls++;
    if(step>=1 && !has(options.prompt,'query_schedule','math-course')) throw Error('Schedule feedback missing');
    if(step>=2 && !has(options.prompt,'query_homework','algebra-task')) throw Error('Homework feedback missing');
    if(step>2) throw Error('Unexpected model call');
    return {content:step===2?[{type:'text',text:'combined-plan'}]:[{type:'tool-call',toolCallId:'call-'+step,toolName:step===0?'query_schedule':'query_homework',input:'{}'}],finishReason:{unified:step===2?'stop':'tool-calls',raw:step===2?'stop':'tool_calls'},usage:{inputTokens:{total:0},outputTokens:{total:0}},warnings:[]};
  }});
  const tools=Object.fromEntries(['query_schedule','query_homework'].map(name=>[name,tool({description:'anonymous ArkTS callback',inputSchema:jsonSchema({type:'object',properties:{},additionalProperties:false}),execute:async()=>{executed.push(name);return nativeQuery(name);}})]));
  const agent=new ToolLoopAgent({model,tools,maxRetries:0});
  const result=await agent.generate({prompt:'Make a plan using both tools'});
  if(calls!==3 || executed.join(',')!=='query_schedule,query_homework' || result.text!=='combined-plan') throw Error('Composite assertion failed');
  return {status:'pass',tools:executed,modelCalls:calls,finalOutput:result.text,feedbackVerified:true};
}
