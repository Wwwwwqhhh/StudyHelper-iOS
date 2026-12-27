import { Agent, Runner, tool } from '@openai/agents-core';
import { ScriptedModel, functionCall, assistantMessage, modelResponder } from '@openai/agents-core/testing';
export async function probe(nativeQuery) {
  const executed=[];
  function hasResult(call, name, text) {
    return Array.isArray(call.request.input) && call.request.input.some(item => item.type==='function_call_result' && item.name===name && JSON.stringify(item.output).includes(text));
  }
  const model=new ScriptedModel([
    [functionCall('query_schedule',{}, {callId:'schedule-call'})],
    modelResponder(call => {
      if(!hasResult(call,'query_schedule','math-course')) throw Error('Schedule result missing from model input');
      return [functionCall('query_homework',{}, {callId:'homework-call'})];
    }),
    modelResponder(call => {
      if(!hasResult(call,'query_schedule','math-course') || !hasResult(call,'query_homework','algebra-task')) throw Error('Combined tool results missing');
      return [assistantMessage('combined-plan')];
    })
  ]);
  const tools=['query_schedule','query_homework'].map(name=>tool({
    name,description:'anonymous ArkTS callback',parameters:{type:'object',properties:{},required:[],additionalProperties:false},
    execute:async()=>{executed.push(name);return nativeQuery(name);}
  }));
  const agent=new Agent({name:'native-composite',model,tools});
  const result=await new Runner({tracingDisabled:true}).run(agent,'Make a plan using both tools',{maxTurns:4});
  if(executed.join(',')!=='query_schedule,query_homework' || model.calls.length!==3 || result.finalOutput!=='combined-plan') throw Error('Composite assertion failed');
  model.assertComplete();
  return {status:'pass',tools:executed,modelCalls:model.calls.length,finalOutput:result.finalOutput,feedbackVerified:true};
}
