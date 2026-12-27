import { StateGraph, Annotation, START, END } from '@langchain/langgraph/web';

// Only orchestration moved here. Native tools still own evidence, validation and drafts.
export async function runCourseGraph(requestJson, ports) {
  const request=JSON.parse(requestJson);
  let outcome={taskId:request.taskId,runId:request.runId,status:'error',text:'未生成可保存课表。',errorCode:'',requests:0};
  const definitions=JSON.parse(request.toolsJson);
  const seen=[];
  const state=Annotation.Root({messages:Annotation(),pending:Annotation(),done:Annotation()});
  const cancelled=()=>{if(ports.isCancelled()){outcome={...outcome,status:'cancelled',text:''};return true;}return false;};
  const fail=(text,errorCode='model_response',retryable=false)=>{Object.assign(outcome,{status:'error',text,errorCode,retryable});return {done:true};};
  try {
    const graph=new StateGraph(state)
      .addNode('model',async s=>{
        if(cancelled())return {done:true};
        if(outcome.requests>=32)return fail('达到本次读取/修正上限，未生成可保存课表。','budget');
        if(JSON.stringify(s.messages).length>700000)return fail('课表超出当前模型上下文预算，未保存部分数据。','budget');
        outcome.requests++;
        const answer=JSON.parse(await ports.complete(JSON.stringify(s.messages),request.toolsJson));
        if(cancelled())return {done:true};
        if(answer.status!=='tools'||!Array.isArray(answer.toolCalls)||answer.toolCalls.length!==1)
          return fail(answer.status==='error'?answer.text:'模型未提交可验证的课表候选，未保存任何数据。',answer.errorCode||'model_response',answer.retryable===true);
        const call=answer.toolCalls[0];
        if(!call||call.type!=='function'||!call.id||!call.function||!definitions.some(t=>t.function.name===call.function.name))
          return fail('模型请求了无效或未开放的工具，未保存。');
        if(seen.includes(call.id))return fail('模型重复调用已完成工具，识别停止。');
        seen.push(call.id);
        const assistant={role:'assistant',content:'',tool_calls:[call]};
        if(typeof answer.reasoningContent==='string')assistant.reasoning_content=answer.reasoningContent;
        return {messages:s.messages.concat([assistant]),pending:call,done:false};
      })
      .addNode('tools',async s=>{
        if(cancelled())return {done:true};
        const call=s.pending;
        const result=JSON.parse(await ports.execute(call.function.name,call.function.arguments,call.id));
        if(cancelled())return {done:true};
        if(result.status==='success'||result.status==='error'){
          outcome={...outcome,...result};return {done:true};
        }
        if(result.status!=='continue')return fail('课表工具返回格式无效，未保存。','tool_result');
        return {messages:s.messages.concat([{role:'tool',tool_call_id:call.id,content:result.text}]),pending:null,done:false};
      })
      .addEdge(START,'model').addConditionalEdges('model',s=>s.done?END:'tools')
      .addConditionalEdges('tools',s=>s.done?END:'model').compile();
    await graph.invoke({messages:JSON.parse(request.messagesJson),pending:null,done:false},{recursionLimit:70});
  } catch { if(!cancelled())fail('课表框架执行失败，未保存；请手动重试。','runtime'); }
  return JSON.stringify(outcome);
}
