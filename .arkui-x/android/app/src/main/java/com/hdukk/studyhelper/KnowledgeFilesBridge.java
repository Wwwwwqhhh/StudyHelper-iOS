package com.hdukk.studyhelper;

import android.app.Activity;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.OpenableColumns;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.ArrayList;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONObject;
import ohos.ace.adapter.capability.bridge.BridgePlugin;

/** Independent knowledge import channel: existing chat attachment limits and behaviour stay intact. */
public final class KnowledgeFilesBridge extends BridgePlugin {
    static final int PICK_KNOWLEDGE = 4521;
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private String pending;
    private boolean disposed;
    KnowledgeFilesBridge(Activity activity) { super("StudyHelperKnowledgeFiles", BridgeType.JSON_TYPE); this.activity=activity; }
    public String openKnowledgeFiles(String id) {
        main.post(() -> {
            if(disposed)return;
            if(pending!=null){callMethod("knowledgeFilesResult",id,"error","已有资料选择正在进行");return;}
            pending=id;
            Intent intent=new Intent(Intent.ACTION_OPEN_DOCUMENT);
            intent.addCategory(Intent.CATEGORY_OPENABLE);intent.setType("*/*");
            intent.putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true);
            intent.putExtra(Intent.EXTRA_MIME_TYPES,new String[]{"text/plain","text/markdown","application/pdf","text/x-markdown",
                "application/vnd.ms-powerpoint","application/vnd.openxmlformats-officedocument.presentationml.presentation",
                "image/png","image/jpeg","image/webp","application/octet-stream"});
            try{activity.startActivityForResult(intent,PICK_KNOWLEDGE);}catch(RuntimeException error){finish(id,"error","无法打开资料选择器");}
        });return "accepted";
    }
    void onFileResult(int result,Intent data){
        final String id=pending;if(id==null)return;
        if(result!=Activity.RESULT_OK){finish(id,"cancelled","");return;}
        final ArrayList<Uri> uris=new ArrayList<>();
        if(data!=null && data.getClipData()!=null){for(int i=0;i<data.getClipData().getItemCount();i++)uris.add(data.getClipData().getItemAt(i).getUri());}
        else if(data!=null && data.getData()!=null)uris.add(data.getData());
        if(uris.isEmpty() || uris.size()>10){finish(id,"error","每次请选择 1—10 份同课程资料");return;}
        new Thread(() -> {
            try {
                JSONArray files=new JSONArray();int batch=0;
                for(Uri uri:uris){
                    String name="";
                    try(Cursor cursor=activity.getContentResolver().query(uri,new String[]{OpenableColumns.DISPLAY_NAME},null,null,null)){
                        if(cursor!=null && cursor.moveToFirst())name=cursor.getString(0);
                    }
                    if(name==null || !name.toLowerCase(Locale.ROOT).matches(".*\\.(md|txt|pdf|ppt|pptx|png|jpg|jpeg|webp)$"))
                        throw new Exception("支持 Markdown、TXT、PDF、PPT、PPTX、PNG、JPEG 和 WebP");
                    ByteArrayOutputStream bytes=new ByteArrayOutputStream();
                    try(InputStream input=activity.getContentResolver().openInputStream(uri)){
                        if(input==null)throw new Exception("无法打开资料");byte[] buffer=new byte[65536];int count;
                        while((count=input.read(buffer))!=-1){if(bytes.size()+count>20*1024*1024)throw new Exception(name+" 超过 20 MiB");bytes.write(buffer,0,count);}
                    }
                    batch+=bytes.size();if(batch>40*1024*1024)throw new Exception("本批资料超过 40 MiB，请分批导入");
                    JSONObject item=new JSONObject();item.put("name",name);item.put("base64",Base64.encodeToString(bytes.toByteArray(),Base64.NO_WRAP));files.put(item);
                }
                final String payload=files.toString();main.post(() -> finish(id,"ok",payload));
            }catch(Exception error){final String message=error.getMessage()==null?"无法读取资料":error.getMessage();main.post(() -> finish(id,"error",message));}
        },"KnowledgeFilesIO").start();
    }
    private void finish(String id,String status,String payload){if(!id.equals(pending))return;pending=null;callMethod("knowledgeFilesResult",id,status,payload);}
    void dispose(){disposed=true;if(pending!=null)finish(pending,"cancelled","");release();}
}
