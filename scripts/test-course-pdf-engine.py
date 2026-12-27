"""Run the packaged PDF reader in an isolated headless Edge profile, never a user browser.
Requires Python websocket-client and Microsoft Edge. No device installation or interaction.
Usage: python scripts/test-course-pdf-engine.py [.local/course-rag/pdf-layout.pdf]
"""
import base64, functools, http.server, io, json, pathlib, struct, subprocess, sys, tempfile, threading, time, urllib.request, zipfile
import websocket

ROOT=pathlib.Path(__file__).resolve().parent.parent
OUTPUT=ROOT/'.local/course-rag'
OUTPUT.mkdir(parents=True,exist_ok=True)
PDF=ROOT/(sys.argv[1] if len(sys.argv)>1 else '.local/course-rag/pdf-layout.pdf')
def image_pdf(encrypted=False,pages=1,jpeg=None):
    """Tiny deterministic local fixture with an actual raster XObject and no text."""
    objects=[b'<< /Type /Catalog /Pages 2 0 R >>',
      f'<< /Type /Pages /Kids [{"3 0 R "*pages}] /Count {pages} >>'.encode(),
      b'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Resources << /XObject << /Im0 5 0 R >> >> /Contents 4 0 R >>',
      b'<< /Length 31 >>\nstream\nq 100 0 0 100 0 0 cm /Im0 Do Q\nendstream',
      b'<< /Type /XObject /Subtype /Image /Width 1 /Height 1 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /ASCIIHexDecode /Length 7 >>\nstream\nFFFFFF>\nendstream']
    if jpeg:
        objects[2]=objects[2].replace(b'200 200',b'720 260')
        drawing=b'q 720 0 0 260 0 0 cm /Im0 Do Q'
        objects[3]=f'<< /Length {len(drawing)} >>\nstream\n'.encode()+drawing+b'\nendstream'
        objects[4]=f'<< /Type /XObject /Subtype /Image /Width 720 /Height 260 /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length {len(jpeg)} >>\nstream\n'.encode()+jpeg+b'\nendstream'
    if encrypted: objects.append(b'<< /Filter /Standard /V 1 /R 2 /Length 40 /O <'+b'00'*32+b'> /U <'+b'00'*32+b'> /P -4 >>')
    data=b'%PDF-1.4\n';offsets=[0]
    for index,obj in enumerate(objects):offsets.append(len(data));data+=f'{index+1} 0 obj\n'.encode()+obj+b'\nendobj\n'
    xref=len(data);data+=f'xref\n0 {len(offsets)}\n0000000000 65535 f \n'.encode()
    data+=b''.join(f'{offset:010d} 00000 n \n'.encode() for offset in offsets[1:])
    encrypt=b' /Encrypt 6 0 R /ID [<00112233445566778899AABBCCDDEEFF> <00112233445566778899AABBCCDDEEFF>]' if encrypted else b''
    return data+b'trailer\n<< /Size '+str(len(offsets)).encode()+b' /Root 1 0 R'+encrypt+b' >>\nstartxref\n'+str(xref).encode()+b'\n%%EOF'

def image_pptx(jpeg):
    presentation='<p:presentation xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><p:sldIdLst><p:sldId id="256" r:id="rId1"/><p:sldId id="257" r:id="rId2"/></p:sldIdLst><p:sldSz cx="12192000" cy="6858000"/></p:presentation>'
    rel=lambda target: '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Target="'+target+'"/></Relationships>'
    slide='''<p:sld xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
      <p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="EAF1EA"/></a:solidFill></p:bgPr></p:bg><p:spTree>
      <p:sp><p:spPr><a:xfrm><a:off x="1219200" y="685800"/><a:ext cx="3657600" cy="1371600"/></a:xfrm></p:spPr>
      <p:txBody><a:bodyPr anchor="ctr"/><a:p><a:pPr algn="ctr"/><a:r><a:rPr sz="2800" b="1"/><a:t>Transport protocol</a:t></a:r></a:p></p:txBody></p:sp>
      <p:pic><p:blipFill><a:blip r:embed="rId1"/></p:blipFill><p:spPr><a:xfrm><a:off x="6096000" y="685800"/>
      <a:ext cx="4876800" cy="2057400"/></a:xfrm></p:spPr></p:pic></p:spTree></p:cSld></p:sld>'''
    buffer=io.BytesIO()
    with zipfile.ZipFile(buffer,'w',zipfile.ZIP_DEFLATED) as deck:
        deck.writestr('ppt/presentation.xml',presentation)
        deck.writestr('ppt/_rels/presentation.xml.rels',rel('slides/slide1.xml').replace('</Relationships>', '<Relationship Id="rId2" Target="slides/slide2.xml"/></Relationships>'))
        deck.writestr('ppt/slides/slide1.xml',slide)
        deck.writestr('ppt/slides/_rels/slide1.xml.rels',rel('../media/example.jpg'))
        deck.writestr('ppt/media/example.jpg',jpeg)
        deck.writestr('ppt/slides/slide2.xml',slide.replace('Transport protocol','Receiver window'))
        deck.writestr('ppt/slides/_rels/slide2.xml.rels',rel('../media/example.jpg'))
    return buffer.getvalue()

def legacy_streams(jpeg):
    def record(kind,data,flags=0): return struct.pack('<HHI',flags,kind,len(data))+data
    properties=record(0xf00b,struct.pack('<HI',0x4104,1),0x13)
    picture_anchor=record(0xf010,struct.pack('<4h',600,2880,5400,3000))
    text_anchor=record(0xf010,struct.pack('<4h',600,360,2400,1900))
    textbox=record(0xf00d,record(3998,struct.pack('<I',0)),15)
    slide=record(1006,record(1036,record(0xf004,text_anchor+textbox,15)+record(0xf004,properties+picture_anchor,15),15),15)
    slide_type=record(4080,record(1011,struct.pack('<I',2))+record(3999,struct.pack('<I',0))+record(4008,b'Legacy transport slide'),15)
    pictures=record(0xf01d,bytes(16)+b'\xff'+jpeg,0x46a0)
    drawing=record(1035,record(0xf000,record(0xf001,record(0xf007,bytes(36),2),15),15),15)
    document=record(1000,slide_type+drawing,15)
    directory=record(6002,struct.pack('<III',0x200001,0,len(document)))
    edit_offset=len(document)+len(slide)+len(directory)
    edit=record(4085,struct.pack('<7I',0,0,0,len(document)+len(slide),1,3,0))
    current=record(4086,struct.pack('<III',0,0xe391c05f,edit_offset))
    return {'Current User':current,'PowerPoint Document':document+slide+directory+edit,'Pictures':pictures}
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self,*args): pass
server=http.server.ThreadingHTTPServer(('127.0.0.1',0),functools.partial(Quiet,directory=str(ROOT)))
threading.Thread(target=server.serve_forever,daemon=True).start()
url=f'http://127.0.0.1:{server.server_port}/entry/src/main/resources/rawfile/knowledge-pdf/index.html'
edge=pathlib.Path('C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe')
profile=tempfile.TemporaryDirectory(prefix='studyhelper-offline-reader-',ignore_cleanup_errors=True)
process=subprocess.Popen([str(edge),'--headless=new','--disable-gpu','--disable-extensions','--no-first-run','--remote-debugging-port=0','--remote-allow-origins=*',f'--user-data-dir={profile.name}',url],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,creationflags=subprocess.CREATE_NO_WINDOW)
ws=None
try:
    for _ in range(100):
        try:
            port=(pathlib.Path(profile.name)/'DevToolsActivePort').read_text().splitlines()[0]
            targets=json.load(urllib.request.urlopen(f'http://127.0.0.1:{port}/json'))
            target=next(item for item in targets if item.get('url','').startswith(url))
            break
        except Exception: time.sleep(.1)
    else: raise RuntimeError('Isolated PDF browser did not start')
    ws=websocket.create_connection(target['webSocketDebuggerUrl'],timeout=120)
    sequence=0
    def call(method,params):
        global sequence
        sequence+=1;ident=sequence;ws.send(json.dumps({'id':ident,'method':method,'params':params}))
        while True:
            response=json.loads(ws.recv())
            if response.get('id')==ident:
                if 'error' in response: raise RuntimeError(response['error'])
                return response['result']
    def evaluate(expression):
        result=call('Runtime.evaluate',{'expression':expression,'awaitPromise':True,'returnByValue':True})
        if 'exceptionDetails' in result: raise RuntimeError(result['exceptionDetails'])
        return result['result'].get('value')
    for _ in range(100):
        if evaluate('typeof window.openKnowledgePdf')=='function': break
        time.sleep(.1)
    else: raise RuntimeError('Packaged PDF modules failed to load')
    if not PDF.exists():
        fixture_url=url.split('/entry/')[0]+'/scripts/fixtures/course-knowledge/pdf-layout.html'
        call('Page.navigate',{'url':fixture_url})
        for _ in range(100):
            if evaluate('location.href+'+json.dumps(' ')+ '+document.readyState')==fixture_url+' complete': break
            time.sleep(.1)
        PDF.write_bytes(base64.b64decode(call('Page.printToPDF',{'preferCSSPageSize':True})['data']))
        call('Page.navigate',{'url':url})
        for _ in range(100):
            if evaluate('typeof window.openKnowledgePdf')=='function': break
            time.sleep(.1)
    started=time.monotonic()
    encoded=base64.b64encode(PDF.read_bytes()).decode()
    evaluate(f'window.openKnowledgePdf({json.dumps(encoded)},2,1)')
    result=json.loads(evaluate('window.knowledgePdfResult'))
    assert not result['error'],result
    assert len(result['pages'])>=3,result
    text='\n'.join(page['text'] for page in result['pages'])
    assert 'TCP' in text and '拥塞' in text and '流量' in text,text[:500]
    assert all(page['page']==index+1 and page['text'].strip() for index,page in enumerate(result['pages']))
    canvas=evaluate('({width:document.getElementById("page").width,height:document.getElementById("page").height,png:document.getElementById("page").toDataURL("image/png")})')
    assert canvas['width']>300 and canvas['height']>300,canvas
    png=base64.b64decode(canvas['png'].split(',')[1]);assert len(png)>10000
    (OUTPUT/'pdf-reader-page2.png').write_bytes(png)
    (OUTPUT/'pdf-reader-extraction.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
    success={'engine':evaluate('navigator.userAgent'),'pdfjs':evaluate('pdfjsLib.version'),'pages':len(result['pages']),'characters':len(text),'seconds':round(time.monotonic()-started,3),'canvas':{k:canvas[k] for k in ['width','height']},'pngBytes':len(png)}
    evaluate('Promise.all([window.showKnowledgePdfPage(1),window.showKnowledgePdfPage(3)])')
    assert '第 3 / 3 页' in evaluate('document.getElementById("status").textContent')
    success['pageNavigationAndConcurrentRendering']=True
    evaluate(f'window.openKnowledgePdf({json.dumps(encoded)},2,21,"pdf",false)')
    for _ in range(30):
        if evaluate('Boolean(document.querySelector(\'[data-page="2"] canvas\'))'): break
        time.sleep(.1)
    else: raise AssertionError('Continuous PDF did not render the cited page')
    assert evaluate('document.querySelectorAll(".document-page").length')==len(result['pages'])
    assert evaluate('document.querySelector(\'[data-page="2"]\').getBoundingClientRect().top')<50
    evaluate('window.scrollTo(0,0)')
    assert evaluate('window.scrollY')==0
    success['continuousPdfAndCitationAnchor']=True
    evaluate('window.openKnowledgePdf("bm90IGEgcGRm",1,2)')
    assert json.loads(evaluate('window.knowledgePdfResult'))['error']
    success['invalidPdfRejected']=True
    for token,(name,fixture,expected) in enumerate([
      ('encryptedRejected',image_pdf(encrypted=True),'不支持加密'),
      ('pageLimitRejected',image_pdf(pages=501),'超过 500 页')],3):
        encoded=base64.b64encode(fixture).decode()
        evaluate(f'window.openKnowledgePdf({json.dumps(encoded)},1,{token})')
        failure=json.loads(evaluate('window.knowledgePdfResult'))
        assert expected in failure['error'],failure
        success[name]=True
    jpeg=base64.b64decode(evaluate('''(() => {
      const canvas=document.createElement('canvas');canvas.width=720;canvas.height=260;
      const ctx=canvas.getContext('2d');ctx.fillStyle='white';ctx.fillRect(0,0,720,260);
      ctx.fillStyle='black';ctx.font='54px Arial';ctx.fillText('TCP FLOW CONTROL',36,94);
      ctx.font='48px Microsoft YaHei';ctx.fillText('可靠传输',36,192);
      return canvas.toDataURL('image/jpeg').split(',')[1];
    })()'''))
    (OUTPUT/'ocr-fixture.jpg').write_bytes(jpeg)
    ocr_probe=base64.b64decode(evaluate('''(() => {
      const c=document.createElement('canvas');c.width=900;c.height=280;
      const ctx=c.getContext('2d');ctx.fillStyle='white';ctx.fillRect(0,0,900,280);ctx.fillStyle='black';
      ctx.font='52px Arial';ctx.fillText('TCP EMBER CHECK',38,84);
      ctx.font='34px Arial';ctx.fillText('TCP uses a reliable ordered byte stream.',38,166);
      ctx.fillText('Lab checkpoint code: MAPLE 742.',38,226);
      return c.toDataURL('image/jpeg').split(',')[1];
    })()'''))
    (OUTPUT/'TCP-Ember-Check.jpg').write_bytes(ocr_probe)
    legacy={key:base64.b64encode(value).decode() for key,value in legacy_streams(jpeg).items()}
    ppt=base64.b64decode(evaluate('''(() => {
      const doc=CFB.utils.cfb_new();
      for(const [name,data] of Object.entries('''+json.dumps(legacy)+''')) {
        CFB.utils.cfb_add(doc,name,Uint8Array.from(atob(data),c=>c.charCodeAt(0)));
      }
      return CFB.write(doc,{type:'base64'});
    })()'''))
    for token,(label,format,contents,expected) in enumerate([
        ('imageOcr','jpg',jpeg,'TCP FLOW CONTROL'),
        ('scannedPdfOcr','pdf',image_pdf(jpeg=jpeg),'TCP FLOW CONTROL'),
        ('pptxOcr','pptx',image_pptx(jpeg),'Transport protocol'),
        ('legacyPptOcr','ppt',ppt,'Legacy transport slide')],10):
        encoded=base64.b64encode(contents).decode()
        evaluate(f'window.openKnowledgePdf({json.dumps(encoded)},1,{token},{json.dumps(format)})')
        result=json.loads(evaluate('window.knowledgePdfResult'))
        assert not result['error'] and not result['warning'],result
        assert expected in result['pages'][0]['text'],result
        assert 'TCP FLOW CONTROL' in result['pages'][0]['text'],result
        assert '传输' in result['pages'][0]['text'].replace(' ',''),result
        success[label]=True
    deck=base64.b64encode(image_pptx(jpeg)).decode()
    evaluate(f'window.openKnowledgePdf({json.dumps(deck)},2,22,"pptx",false)')
    for _ in range(30):
        if evaluate('document.querySelector(\'[data-page="2"] .page-content\').textContent.includes("Receiver window")'): break
        time.sleep(.1)
    else: raise AssertionError('Continuous PPTX did not render the cited slide')
    assert evaluate('document.querySelectorAll(".document-page").length')==2
    geometry=evaluate('''(() => {
      const page=document.querySelector('[data-page="2"] .slide-canvas');
      const [text,image]=page.querySelectorAll('.slide-object');
      return {ratio:Math.round(page.clientWidth/page.clientHeight*100),color:getComputedStyle(page).backgroundColor,
        text:text.style.left,image:image.style.left,font:text.querySelector('span').style.fontWeight,
        top:text.getBoundingClientRect().top-image.getBoundingClientRect().top};
    })()''')
    assert geometry=={'ratio':178,'color':'rgb(234, 241, 234)','text':'10%','image':'50%','font':'bold','top':0},geometry
    assert evaluate('document.querySelector(\'[data-page="2"]\').getBoundingClientRect().top')<50
    success['continuousPptxAndCitationAnchor']=True
    encoded_legacy=base64.b64encode(ppt).decode()
    evaluate(f'window.openKnowledgePdf({json.dumps(encoded_legacy)},1,23,"ppt",false)')
    for _ in range(30):
        if evaluate('document.querySelectorAll(".slide-object").length')==2: break
        time.sleep(.1)
    else: raise AssertionError('Legacy PPT did not restore the two positioned objects')
    assert evaluate('document.querySelector(".slide-object").style.left')=='6.25%'
    assert evaluate('document.querySelector(".slide-object+ .slide-object").style.left')=='50%'
    success['legacyPptAnchoredPreview']=True
    captures=[('image','jpg',jpeg,1),('pdf','pdf',image_pdf(jpeg=jpeg),1),
              ('pptx','pptx',image_pptx(jpeg),2),('ppt','ppt',ppt,1)]
    for token,(label,format,contents,page) in enumerate(captures,30):
        encoded=json.dumps(base64.b64encode(contents).decode())
        evaluate(f'window.openKnowledgePdf({encoded},{page},{token},"{format}",false,true)')
        result=json.loads(evaluate('window.knowledgePdfResult'))
        assert not result['error'] and not result['pages'],(label,result['error'])
        image=result['imageBase64']
        assert base64.b64decode(image).startswith(b'\xff\xd8'),label
        # Both the left title and the right embedded image must survive slide capture.
        if format=='pptx':
            colors=evaluate('''(async () => {
              const image = new Image();
              image.src = 'data:image/jpeg;base64,''' + image + '''';
              await image.decode();
              const surface = document.createElement('canvas');
              surface.width=image.width; surface.height=image.height;
              const ctx=surface.getContext('2d');ctx.drawImage(image,0,0);
              function darkPixels(x,y,w,h) {
                return ctx.getImageData(x,y,w,h).data.filter((value,index)=>index%4===0 && value<100).length;
              }
              return [darkPixels(120,67,360,135),darkPixels(600,67,480,202)];
            })()''')
            assert min(colors)>100,colors
        success[label+'PageCapture']=True
    evaluate(f'window.openKnowledgePdf({json.dumps(deck)},3,39,"pptx",false,true)')
    assert json.loads(evaluate('window.knowledgePdfResult'))['error']=='资料页码无效'
    success['invalidCapturePageRejected']=True
    evaluate(f'window.openKnowledgePdf({json.dumps(base64.b64encode(image_pdf()).decode())},1,20)')
    blank=json.loads(evaluate('window.knowledgePdfResult'))
    assert not blank['error'] and not blank['pages'][0]['text'] and blank['warning'],blank
    (OUTPUT/'pdf-engine-result.json').write_text(json.dumps(success,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(success,ensure_ascii=False,indent=2))
finally:
    if ws:
        try: call('Browser.close',{})
        except Exception: pass
        ws.close()
    try: process.wait(timeout=10)
    except subprocess.TimeoutExpired: process.terminate()
    server.shutdown()
    profile.cleanup()
