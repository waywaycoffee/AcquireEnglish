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
uniform float tilt;
uniform float turn;
uniform float lean;
uniform sampler2D face;
uniform sampler2D fromLip;
uniform sampler2D toLip;
uniform sampler2D eyes;
uniform sampler2D happy;
out vec4 fragColor;
float hill(vec2 p,vec2 radius){vec2 q=p/radius;return exp(-dot(q,q));}
void main(){
  vec2 p=FlutterFragCoord().xy/size*660.0+vec2(30.,18.);
  vec2 h=p-vec2(358.,393.);
  float head=1.-smoothstep(467.,610.,p.y);
  float breath=sin(1.65*t);
  float sway=.72*sin(t*1.48)+.28*sin(t*.73);
  float roll=.012*breath+tilt-.015*nod;
  float yaw=.019*sway+.078*turn;
  float pitch=.014*breath-.105*nod+.023*brow;
  vec2 nose=p-vec2(358.,346.);
  float depth=170.*sqrt(max(.035,1.-dot((h+vec2(0.,111.))/vec2(222.,308.),(h+vec2(0.,111.))/vec2(222.,308.))))+39.*hill(nose,vec2(34.,55.));
  // Fade displacement near the source boundary, keeping the crop filled.
  vec2 original=p;
  p-=h*(.057*lean)+vec2(12.*turn,12.*nod);
  p-=head*(vec2(yaw,-pitch)*depth+roll*vec2(-h.y,h.x)+h*.007*listen);
  // The shoulders trail the head and lift slightly on each breath.
  float shoulders=1.-head;
  p-=vec2(3.5*sway+2.*shoulders*sin(t*1.48-.55),
          -breath*(1.6+4.2*shoulders));
  p.y+=shoulders*h.x*.007*sway;
  vec2 margin=min(original,720.-original);
  p=mix(original,p,smoothstep(vec2(14.),vec2(88.),margin));
  vec2 q=p-vec2(356.,422.);
  p.y-=4.*jaw*hill(q-vec2(0.,53.),vec2(95.,36.));
  vec2 eye=p-(p.x<352.?vec2(291.,278.):vec2(412.,270.));
  float cheek=hill(vec2(abs(q.x)-87.,q.y+75.),vec2(54.,56.));
  float corner=hill(vec2(abs(q.x)-54.,q.y+21.),vec2(24.,23.));
  p.y+=4.3*brow*hill(eye+vec2(0.,44.),vec2(51.,22.))+smile*(3.6*cheek+1.95*corner+1.35*hill(eye-vec2(0.,16.),vec2(31.,11.)));
  p.x-=sign(q.x)*smile*(1.5*corner+1.25*cheek);
  float iris=(1.-smoothstep(14.,31.,abs(eye.x)))*(1.-smoothstep(6.,12.,abs(eye.y)))*(1.-blink);
  float gaze=smoothstep(.3,.41,mod(t,4.7))-smoothstep(.89,1.01,mod(t,4.7));
  p-=iris*vec2(3.5*gaze-32.*yaw,1.4*gaze+23.*pitch);
  vec2 uv=p/720.;
  vec2 l=(p-vec2(356.,422.))/vec2(110.,65.);
  vec2 e=(p-vec2(355.,264.))/vec2(162.,82.);
  vec4 skin=texture(face,uv);
  vec4 lips=mix(texture(fromLip,uv),texture(toLip,uv),blend);
  vec4 grin=texture(happy,uv);
  vec4 expression=mix(mix(skin,grin,.48*smile),texture(eyes,uv),blink);
  skin=mix(skin,expression,1.-smoothstep(.5,1.,dot(e,e)));
  fragColor=mix(skin,lips,1.-smoothstep(.48,1.,dot(l,l)));
}
