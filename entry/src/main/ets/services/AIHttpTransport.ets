import http from '@ohos.net.http';
import util from '@ohos.util';
import { AIHttpRequest, AIHttpResponse, AIHttpTransport, AIHttpTransportError } from '../models/AIChatModels';

interface NativeHttpFailure {
  code?: number;
}

export class NativeAIHttpTransport implements AIHttpTransport {

  private active: Set<http.HttpRequest> = new Set();

  cancel(): void {
    for (const client of this.active) {
      client.destroy();
    }
    this.active.clear();
  }

  async send(request: AIHttpRequest): Promise<AIHttpResponse> {
    let client: http.HttpRequest | undefined = undefined;
    try {
      client = http.createHttp();
      this.active.add(client);
      const options: http.HttpRequestOptions = {
        method: request.method === 'GET' ? http.RequestMethod.GET :
          request.method === 'DELETE' ? http.RequestMethod.DELETE : http.RequestMethod.POST,
        header: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + request.apiKey },
        expectDataType: http.HttpDataType.STRING,
        connectTimeout: request.connectTimeoutMs,
        readTimeout: request.readTimeoutMs,
        usingCache: false
      };
      if (request.upload !== undefined) {

        const bytes = new util.Base64Helper().decodeSync(request.upload.base64);
        options.header = { 'Content-Type': 'multipart/form-data', 'Authorization': 'Bearer ' + request.apiKey };
        options.multiFormDataList = [
          { name: 'purpose', contentType: 'text/plain', data: 'file-extract' },
          { name: 'file', contentType: request.upload.mime, remoteFileName: request.upload.filename, data: bytes.buffer }
        ];
      } else if (request.method !== 'GET' && request.method !== 'DELETE') {
        options.extraData = request.body;
      }
      const response: http.HttpResponse = await client.request(request.url, options);
      console.info('AI HTTP response: status=' + response.responseCode.toString() + ', type=' + typeof response.result);
      if (typeof response.result !== 'string') {
        throw new Error('Unsupported response type');
      }
      return { statusCode: response.responseCode, body: response.result };
    } catch (error) {

      const failure: NativeHttpFailure | undefined = error !== null && typeof error === 'object' ? error as NativeHttpFailure : undefined;
      console.warn('AI HTTP transport failed, code=' +
        (typeof failure?.code === 'number' ? failure.code.toString() : 'unknown'));
      throw new AIHttpTransportError(typeof failure?.code === 'number' ? failure.code : 0);
    } finally {

      if (client !== undefined && this.active.delete(client)) {
        client.destroy();
      }
    }
  }
}
