import http from '@ohos.net.http';
import fs from '@ohos.file.fs';
import webview from '@ohos.web.webview';
import { common } from '@kit.AbilityKit';
import { chaoxingWrongImageUrl } from './ChaoxingWrongQuestionService';
import { MOBILE_WEB_USER_AGENT } from './MobileWebUserAgent';

export async function downloadChaoxingWrongImage(context: common.Context,url: string): Promise<string> {
  if(!chaoxingWrongImageUrl(url))throw new Error('未支持的学习通图片地址');
  const origin: string=(url.match(/^https:\/\/[^/]+/)||[])[0]||'';
  const cookie: string=await webview.WebCookieManager.fetchCookie(origin);
  const request: http.HttpRequest=http.createHttp();
  const root: string=context.filesDir+'/wrong-question-images';
  if(!await fs.access(root))await fs.mkdir(root,true);
  const path: string=root+'/image-'+Date.now().toString()+'-'+Math.floor(Math.random()*1000000000).toString()+'.jpg';
  try{
    const response: http.HttpResponse=await request.request(url,{method:http.RequestMethod.GET,expectDataType:http.HttpDataType.ARRAY_BUFFER,
      header:{'Cookie':cookie,'Referer':'https://mooc1.chaoxing.com/','User-Agent':MOBILE_WEB_USER_AGENT},connectTimeout:15000,readTimeout:30000});
    if(response.responseCode!==200||!(response.result instanceof ArrayBuffer))throw new Error('学习通题目图片读取失败，请确认登录状态');
    const contentType: string=JSON.stringify(response.header).toLowerCase();
    if(!contentType.includes('image/'))throw new Error('图片接口返回了非图片内容，未导入');
    const bytes: ArrayBuffer=response.result as ArrayBuffer;
    if(!bytes.byteLength||bytes.byteLength>32*1024*1024)throw new Error('题目图片为空或超过32 MiB');
    const file: fs.File=await fs.open(path,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE);
    try{let offset: number=0;while(offset<bytes.byteLength){const remaining: ArrayBuffer=bytes.slice(offset);const count: number=await fs.write(file.fd,remaining);
      if(count<=0)throw new Error('题目图片保存失败');offset+=count;}}
    finally{await fs.close(file);}
    return 'file://'+path;
  }catch(error){if(await fs.access(path))await fs.unlink(path);throw error as Error;}
  finally{request.destroy();}
}
