import { StateGraph, Annotation, START, END } from '@langchain/langgraph/web';

// Site parsing and credentials stay native; the graph owns course-level progression.
export async function runHomeworkGraph(requestJson, ports) {
  const request = JSON.parse(requestJson);
  const state = Annotation.Root({ index: Annotation(), finished: Annotation() });
  const results = [];
  const graph = new StateGraph(state)
    .addNode('course', async s => {
      if (ports.isCancelled()) return {finished:true};
      const item = request.courses[s.index];
      try {
        const result = JSON.parse(await ports.execute('read_course', JSON.stringify(item), request.runId));
        if (ports.isCancelled()) return {finished:true};
        if (result.status !== 'ok') results.push({course:item.title,status:'error',message:result.message});
        else {
          const saved = JSON.parse(await ports.execute('save_course', JSON.stringify(result), request.runId));
          results.push({course:item.title,status:saved.status,message:saved.message});
        }
      } catch { results.push({course:item.title,status:'error',message:'该课程读取或保存失败，保留原数据。'}); }
      return {index:s.index+1,finished:s.index+1>=request.courses.length};
    })
    .addEdge(START,'course').addConditionalEdges('course',s=>s.finished?END:'course').compile();
  if (request.courses.length > 0 && request.courses.length <= 64)
    await graph.invoke({index:0,finished:false},{recursionLimit:70});
  else if (request.courses.length > 64) throw new Error('Course budget exceeded');
  return JSON.stringify({runId:request.runId,cancelled:ports.isCancelled(),results});
}
