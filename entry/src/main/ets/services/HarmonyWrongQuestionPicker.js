import photoAccessHelper from '@ohos.file.photoAccessHelper';
import cameraPicker from '@ohos.multimedia.cameraPicker';
import camera from '@ohos.multimedia.camera';
import fs from '@ohos.file.fs';
import fileUri from '@ohos.file.fileuri';
import {copyWrongQuestionImage} from './HarmonyWrongQuestionImages';
export async function pickImage(context,takePhoto){
  if(!takePhoto){
    const result=await new photoAccessHelper.PhotoViewPicker().select({MIMEType:photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,maxSelectNumber:1});
    return result.photoUris.length?copyWrongQuestionImage(context,result.photoUris[0]):null;
  }
  const temporary=context.cacheDir+'/wrong-camera-'+Date.now()+'.jpg';
  const file=await fs.open(temporary,fs.OpenMode.CREATE|fs.OpenMode.READ_WRITE);await fs.close(file);
  try{
    const result=await cameraPicker.pick(context,[cameraPicker.PickerMediaType.PHOTO],{cameraPosition:camera.CameraPosition.CAMERA_POSITION_BACK,saveUri:fileUri.getUriFromPath(temporary)});
    return result.resultCode===0?await copyWrongQuestionImage(context,result.resultUri):null;
  }finally{if(await fs.access(temporary))await fs.unlink(temporary);}
}
