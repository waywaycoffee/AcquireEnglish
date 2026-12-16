#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 size;
uniform float t;
uniform float listen;
uniform float smile;
uniform float brow;
uniform float blink;
uniform float jaw;
uniform float blend;
uniform float nod;
uniform vec2 gaze;
uniform float mouthSmile;
uniform float tilt;
uniform float turn;
uniform float lean;
uniform vec2 leftEye;
uniform vec2 rightEye;
uniform vec2 mouthCenter;
uniform float miaProfile;
uniform sampler2D face;
uniform sampler2D fromLip;
uniform sampler2D toLip;
uniform sampler2D eyes;
uniform sampler2D happy;
out vec4 fragColor;
float hill(vec2 p,vec2 radius){vec2 q=p/radius;return exp(-dot(q,q));}
void main(){
  vec2 pixel=FlutterFragCoord().xy;
  vec2 p=pixel/size*660.0+vec2(30.,18.);
  // Register Mia's 1122 x 1402 portrait to the 720 x 720 phoneme pack.
  // Eye midpoints (553,279) and (351.5,274), lips (558,416) and
  // (356,411). Use one uniform display scale even in a tall stage.
  const vec2 photo=vec2(1122.,1402.);
  const vec2 origin=vec2(166.,5.);
  const vec2 registration=vec2(1.10,1.);
  if(miaProfile>.5){
    float scale=min(photo.x/size.x,photo.y/size.y);
    vec2 source=pixel*scale+vec2((photo.x-size.x*scale)*.5,0.);
    p=(source-origin)/registration;
  }
  vec2 eyeCenter=(leftEye+rightEye)*.5;
  vec2 h=p-(mouthCenter+vec2(2.,-29.));
  float head=1.-smoothstep(467.,610.,p.y);
  float breath=sin(1.49*t+.21*sin(.53*t));
  float sway=.67*sin(t*1.11)+.33*sin(t*.64);
  float roll=.012*breath+tilt-.015*nod;
  float yaw=.019*sway+.078*turn;
  float pitch=.014*breath-.105*nod+.023*brow;
  vec2 nose=p-mix(eyeCenter,mouthCenter,.49);
  float depth=170.*sqrt(max(.035,1.-dot((h+vec2(0.,111.))/vec2(222.,308.),(h+vec2(0.,111.))/vec2(222.,308.))))+39.*hill(nose,vec2(34.,55.));
  vec2 original=p;
  p-=h*(.057*lean)+vec2(12.*turn,12.*nod);
  p-=head*(vec2(yaw,-pitch)*depth+roll*vec2(-h.y,h.x)+h*.007*listen);
  // The shoulders trail the head and lift slightly on each breath.
  float shoulders=1.-head;
  p-=vec2(3.5*sway+2.*shoulders*sin(t*1.11-.55),
          -breath*(1.6+4.2*shoulders));
  p.y+=shoulders*h.x*.007*sway;
  // Ease each axis back to the source coordinates near its crop boundary.
  if(miaProfile>.5){
    // Anchor the hands at the waist. Let the shoulders follow the spine
    // without transferring a nod or head turn down into the elbows.
    vec2 source=origin+original*registration;
    float torso=1.-smoothstep(490.,1260.,source.y);
    vec2 spine=vec2(4.*sway+3.*turn,-4.*breath+2.*nod);
    p=original+mix(spine,p-original,head)*torso;
    vec2 margin=min(source,photo-source);
    p=mix(original,p,smoothstep(vec2(4.),vec2(55.),margin));
  }else{
    vec2 margin=min(original,720.-original);
    p=mix(original,p,smoothstep(vec2(14.),vec2(88.),margin));
  }
  vec2 q=p-mouthCenter;
  p.y-=4.*jaw*hill(q-vec2(0.,53.),vec2(95.,36.));
  vec2 eye=p-(p.x<eyeCenter.x?leftEye:rightEye);
  float cheek=hill(vec2(abs(q.x)-87.,q.y+75.),vec2(54.,56.));
  float corner=hill(vec2(abs(q.x)-54.,q.y+21.),vec2(24.,23.));
  p.y+=4.3*brow*hill(eye+vec2(0.,44.),vec2(51.,22.))+smile*(3.6*cheek+1.95*corner+1.35*hill(eye-vec2(0.,16.),vec2(31.,11.)));
  p.x-=sign(q.x)*smile*(1.5*corner+1.25*cheek);
  float iris=(1.-smoothstep(14.,31.,abs(eye.x)))*(1.-smoothstep(6.,12.,abs(eye.y)))*(1.-blink);
  p-=iris*(gaze+vec2(-20.*yaw,15.*pitch));
  vec2 uv=p/720.;
  vec2 l=(p-mouthCenter)/vec2(110.,65.);
  vec2 e=(p-eyeCenter-vec2(3.5,-10.))/vec2(162.,82.);
  vec2 faceUV=miaProfile>.5 ? (origin+p*registration)/photo : uv;
  vec4 skin=texture(face,faceUV);
  // Register the smile lip line to the neutral face before blending.
  float lipArea=hill(p-(mouthCenter-vec2(0.,14.)),vec2(86.,47.));
  vec2 delta=vec2(.16*(p.x-mouthCenter.x),-10.)*lipArea;
  // Mia has a registered smile frame. Other packs carry larger pose changes;
  // keep their own closed lips and let the cheeks carry the smile.
  vec2 lipUV=(p-delta*mouthSmile*miaProfile)/720.;
  vec4 lips=mix(texture(fromLip,lipUV),texture(toLip,lipUV),blend);
  lips=mix(lips,texture(happy,lipUV+delta/720.),mouthSmile*miaProfile);
  vec4 grin=texture(happy,uv);
  vec4 expression=mix(mix(skin,grin,.48*smile*miaProfile),texture(eyes,uv),blink);
  skin=mix(skin,expression,1.-smoothstep(.5,1.,dot(e,e)));
  fragColor=mix(skin,lips,1.-smoothstep(.48,1.,dot(l,l)));
}
