package com.hdukk.studyhelper;

import android.app.Activity;
import android.content.Intent;
import android.content.ClipData;
import android.net.Uri;
import android.os.Handler;
import android.os.Looper;
import android.provider.MediaStore;
import android.graphics.BitmapFactory;
import java.io.File;
import java.io.InputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.UUID;
import ohos.ace.adapter.capability.bridge.BridgePlugin;

public final class WrongQuestionBridge extends BridgePlugin {
    static final int PICK_IMAGE=4521, TAKE_IMAGE=4522;
    private final Activity activity;
    private final Handler main=new Handler(Looper.getMainLooper());
    private String pending;
    private File capture;
    private boolean disposed;
    WrongQuestionBridge(Activity activity) { super("StudyHelperWrongQuestions",BridgeType.JSON_TYPE);this.activity=activity; }
    public String pickWrongImage(String id,boolean camera) {
        main.post(()->{
            if(disposed)return;
            if(pending!=null){callMethod("wrongImageResult",id,"error","已有图片选择正在进行");return;}
            pending=id;
            try {
                Intent intent;
                if(camera){
                    capture=WrongQuestionImageProvider.image(activity,"image-"+UUID.randomUUID()+".jpg");
                    if(!capture.createNewFile())throw new IOException("Output unavailable");
                    Uri uri=new Uri.Builder().scheme("content").authority(activity.getPackageName()+".wrongimages").appendPath(capture.getName()).build();
                    intent=new Intent(MediaStore.ACTION_IMAGE_CAPTURE).putExtra(MediaStore.EXTRA_OUTPUT,uri);
                    intent.setClipData(ClipData.newRawUri("photo",uri));
                    intent.addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION|Intent.FLAG_GRANT_READ_URI_PERMISSION);
                }else{
                    intent=new Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("image/*");
                }
                activity.startActivityForResult(intent,camera?TAKE_IMAGE:PICK_IMAGE);
            }catch(Exception error){discardCapture();finish(id,"error","无法打开相机或相册，请检查设备能力");}
        });return "accepted";
    }
    void onImageResult(int request,int result,Intent data){
        String id=pending;if(id==null)return;
        if(result!=Activity.RESULT_OK){discardCapture();finish(id,"cancelled","");return;}
        File taken=capture;capture=null;
        Uri uri=data==null?null:data.getData();
        new Thread(()->{
            File output=taken;
            try{
                if(request==PICK_IMAGE){
                    if(uri==null)throw new IOException("No image");
                    String type=activity.getContentResolver().getType(uri);
                    String ext="image/png".equals(type)?"png":"image/webp".equals(type)?"webp":"image/gif".equals(type)?"gif":"image/heic".equals(type)?"heic":"jpg";
                    output=WrongQuestionImageProvider.image(activity,"image-"+UUID.randomUUID()+"."+ext);
                    try(InputStream input=activity.getContentResolver().openInputStream(uri);FileOutputStream out=new FileOutputStream(output)){
                        if(input==null)throw new IOException("Image unavailable");byte[] buffer=new byte[65536];int total=0,n;
                        while((n=input.read(buffer))!=-1){total+=n;if(total>32*1024*1024)throw new IOException("单张图片不能超过 32 MiB");out.write(buffer,0,n);}
                    }
                }
                if(output==null||output.length()==0||output.length()>32*1024*1024)throw new IOException("图片为空或超过 32 MiB");
                BitmapFactory.Options options=new BitmapFactory.Options();options.inJustDecodeBounds=true;BitmapFactory.decodeFile(output.getPath(),options);
                if(options.outWidth<=0||options.outHeight<=0)throw new IOException("无法读取该图片格式");
                final String name=output.getName();main.post(()->{if(disposed){try{deleteWrongImage(name);}catch(Exception ignored){}}else finish(id,"ok",name);});
            }catch(Exception error){if(output!=null)output.delete();main.post(()->finish(id,"error",error.getMessage()==null?"读取图片失败":error.getMessage()));}
        },"StudyHelperWrongImageIO").start();
    }
    public String deleteWrongImage(String name){
        try{File image=WrongQuestionImageProvider.image(activity,name);return !image.exists()||image.delete()?"ok":"error";}catch(IOException error){return "error";}
    }
    public String backgroundApp(){main.post(()->activity.moveTaskToBack(true));return "ok";}
    private void discardCapture(){if(capture!=null){capture.delete();capture=null;}}
    private void finish(String id,String status,String value){if(!id.equals(pending))return;pending=null;callMethod("wrongImageResult",id,status,value);}
    void dispose(){disposed=true;discardCapture();if(pending!=null)finish(pending,"cancelled","");release();}
}
