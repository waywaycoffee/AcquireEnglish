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
uniform vec2 leftElbow;
uniform vec2 rightElbow;
uniform vec2 spine;
uniform vec2 leftShoulder;
uniform vec2 rightShoulder;
uniform vec2 drape;
uniform vec4 leftHand;
uniform vec4 rightHand;
uniform vec2 leftHair;
uniform vec2 rightHair;
uniform vec2 hairMiddle;
uniform vec2 hairTip;
uniform sampler2D face;
uniform sampler2D fromLip;
uniform sampler2D toLip;
uniform sampler2D eyes;
uniform sampler2D happy;
out vec4 fragColor;
float hill(vec2 p,vec2 radius){vec2 q=p/radius;return exp(-dot(q,q));}
// Positive x points towards the outside of each shoulder. Coordinates stay
// attached to the material rather than sliding across it in screen space.
float seam(float y, float side){
  float belt=side<0.?288.:280.;
  return mix(335.,belt,smoothstep(700.,1060.,y))
         +clamp(y-1225.,0.,175.)*.255;
}
float ridge(float x) {
  float inv=1./(1.+x*x);
  return 3.*x*inv*inv;
}
vec2 shoulderAt(float side) {
  return side<0.?leftShoulder:rightShoulder;
}

// Distribute the clavicle displacement into the yoke. The sternum follows
// the spine and the waist stays anchored even during a large reach.
vec2 studioSource(vec2 world) {
  float side=world.x<0.?-1.:1.;
  float waist=1.-smoothstep(710.,1390.,world.y);
  // Move the entire skull by one offset. Applying a different share of
  // each breath to the forehead and the jaw changed the face height.
  float collar=smoothstep(500.,680.,world.y);
  vec2 motion=vec2(spine.x*(1.-.16*collar),
                   -spine.y*mix(.26,1.,collar))*waist;
  float across=abs(world.x-motion.x);
  vec2 lift=shoulderAt(side)-vec2(side*341.+spine.x*.84,680.-spine.y);
  // The outer sleeve follows the joint, but a raised shoulder must not
  // tug the ear or the jaw up with it. Start earlier at the outer edge.
  float outside=smoothstep(145.,328.,across);
  float yoke=smoothstep(mix(520.,390.,outside),675.,world.y)
             *(1.-smoothstep(748.,1270.,world.y));
  motion+=lift*(yoke*outside);
  return world+vec2(561.,0.)-motion;
}

// The far lock tucks behind the collar. The front lock crosses the yoke
// and curves towards the left elbow. Work in studio material coordinates,
// so the roots follow the head and the same lock runs across the neck seam.
// Only shift the material lookup, never the lips, eye anchors or sleeve cut.
vec2 hairSource(vec2 uv) {
  float y=uv.y;
  if(y<317. || y>1158.) return uv;
  float x=uv.x-561.;
  float root=smoothstep(317.,492.,y);
  float inside=174.-65.*smoothstep(404.,541.,y);
  if(x>0.){
    float back=smoothstep(inside+24.,inside+92.,x)*(1.-smoothstep(487.,608.,y));
    return uv-rightHair*(root*back);
  }
  float tail=smoothstep(713.,1044.,y);
  float across=-x;
  float inner=smoothstep(inside+82.*tail,inside+67.+70.*tail,across);
  // Pin the exposed shoulder cap and keep a vanishing displacement
  // at the boundary where material sampling switches to the sleeve.
  float cap=smoothstep(461.,597.,y)*(1.-smoothstep(636.,735.,y));
  float hang=smoothstep(681.,813.,y)*(1.-smoothstep(929.,1057.,y));
  float edge=315.-30.*tail-24.*cap+90.*hang;
  float outer=1.-smoothstep(edge-64.,edge,across);
  float pin=root*inner*outer*(1.-smoothstep(1055.,1158.,y));
  vec2 bend=mix(leftHair,hairMiddle,smoothstep(499.,740.,y));
  bend=mix(bend,hairTip,tail);
  return uv-bend*pin;
}

// Smooth penumbra from the raised forearm and palm. Only the actual shirt
// receives shadows, so they never spill onto the surrounding UI.
float armShadow(vec2 pos, vec2 elbow, vec4 hand) {
  vec2 v=hand.xy-elbow;
  float u=clamp(dot(pos-elbow,v)/max(dot(v,v),1.),0.,1.);
  vec2 d=pos-elbow-v*u;
  vec2 h=pos-hand.zw;
  float fore=1.-smoothstep(1600.,18300.,dot(d,d));
  float palm=1.-smoothstep(1900.,34400.,dot(h,h));
  return max(fore*.23,palm*.29);
}
vec4 garment(vec2 world,vec2 src) {
  const vec2 photo=vec2(1122.,1402.);
  float side=src.x<561.?-1.:1.;
  float width=abs(src.x-561.);
  float tension=side<0.?drape.x:drape.y;
  vec2 shoulder=shoulderAt(side);
  vec2 bone=(side<0.?leftElbow:rightElbow)-shoulder;
  float flex=clamp((514.-bone.y)/138.,0.,1.);
  float pull=.70*tension+.30*flex;
  float y=src.y;
  // Diagonal tension lines fan towards the placket from the axilla.
  // Avoid the neckline, long hair and the outer silhouette.
  float room=side<0.?smoothstep(1060.,1210.,y):smoothstep(720.,875.,y);
  float cloth=room*smoothstep(30.,164.,width)*(1.-smoothstep(246.,306.,width))
             *(1.-smoothstep(1160.,1400.,y));
  float x=288.-width;
  float line=y-907.+pull*49.-x*(.27+.0009*x);
  float fall=ridge(line/22.)+.52*ridge((line-39.-x*.29)/16.);
  float crease=ridge((width-190.+.18*(y-894.)-31.*pull)/21.);
  float drag=pull*cloth;
  vec2 uv=src+drag*vec2(side*(3.5*crease-6.),8.+4.*fall);
  vec4 torso=texture(face,hairSource(uv)/photo);
  torso.rgb*=1.+drag*(.15*fall+.093*crease);
  vec4 result=torso;
  if(width>174.){
    vec2 v=world-shoulder;
    float along=dot(v,bone)/dot(bone,bone);
    float across=dot(v,vec2(bone.y,-bone.x))/length(bone);
    vec2 ref=vec2(341.*side,680.)+vec2(42.*side,514.)*along+
             vec2(.99668,-.08144*side)*across;
    float joint=smoothstep(680.,904.,y);
    vec2 coord=mix(src,ref+vec2(561.,0.),joint);
    float sleeveEdge=abs(coord.x-561.)-seam(coord.y,side);
    // Keep a continuous patch under the sleeve until the actual armpit.
    // Multiplying two complementary alpha ramps used to expose the backdrop.
    float overlap=mix(20.+39.*pull,-6.,smoothstep(849.,1040.,coord.y));
    float sleeveMask=smoothstep(-overlap-3.,-overlap+3.,sleeveEdge);
    float keep=1.-smoothstep(-2.,2.,width-seam(y,side));
    float inner=across*side;
    // On flexion the inside bunches earlier than the stretched outside.
    float bunch=smoothstep(.23,.63,along)*(1.-smoothstep(.96,1.11,along))
                *(1.-smoothstep(49.,84.,abs(across)))*pull;
    float fold=coord.y-1084.+inner*(.15-.0021*inner)+pull*37.;
    float pleat=ridge(fold/17.)+.65*ridge((fold-43.-inner*.18)/13.)
               +.43*ridge((fold+70.+inner*.34)/22.);
    vec2 tex=coord+vec2(side*1.8,5.4)*bunch*pleat;
    // The photographed inner sleeve touches the torso up to y=1060.
    // Wrap blue fabric around the newly exposed edge, never the adjacent
    // torso or the narrow transparent strip between the two.
    float turnIn=max(0.,30.-sleeveEdge)*.68;
    tex.x+=side*turnIn*smoothstep(705.,879.,coord.y);
    if(side<0.){
      // The photographed front lock covers part of the inner sleeve. Carry
      // the low-chroma strands in front of the arm and extend clean blue
      // fabric underneath instead of lifting a second lock with the elbow.
      float cover=smoothstep(681.,803.,y)*(1.-smoothstep(992.,1090.,y))
                 *(1.-smoothstep(354.,390.,width));
      float strandMask=1.-smoothstep(.007,.078,torso.b-torso.r);
      keep=max(keep,cover*strandMask);
      float under=smoothstep(648.,802.,coord.y)*(1.-smoothstep(996.,1164.,coord.y));
      tex.x-=.73*under*max(0.,tex.x-156.);
    }
    vec4 sleeve=texture(face,tex/photo);
    sleeve.rgb*=1.-.22*clamp(turnIn/24.,0.,1.);
    float cuff=1197.+sqrt(max(0.,86.*86.-across*across))*.73;
    sleeve*=sleeveMask*(1.-smoothstep(cuff-8.,cuff,coord.y));
    sleeve.rgb*=1.-.052*flex+.22*bunch*pleat;
    vec4 trunk=torso*keep;
    // Blend the source coordinates, not two distinct outer silhouettes.
    float split=max(joint,smoothstep(315.,362.,width));
    result=mix(torso,trunk+sleeve*(1.-trunk.a),split);
  }
  vec2 contact=world-vec2(16.,24.);
  float shade=max(armShadow(contact,leftElbow,leftHand),armShadow(contact,rightElbow,rightHand));
  result.rgb*=1.-shade*smoothstep(598.,718.,y);
  return result;
}
// Register Mia's 1122 x 1402 portrait to the 720 x 720 phoneme pack.
// Eye midpoints (553,279) and (351.5,274), lips (558,416) and (356,411).
const vec2 studioSize=vec2(1122.,1402.);
const vec2 origin=vec2(166.,5.);
const vec2 registration=vec2(1.10,1.);
vec4 portrait(vec2 p) {
  const vec2 photo=studioSize;
  vec2 eyeCenter=(leftEye+rightEye)*.5;
  vec2 h=p-(mouthCenter+vec2(2.,-29.));
  float head=1.-smoothstep(467.,610.,p.y);
  float breath=sin(1.49*t+.21*sin(.53*t));
  float sway=.67*sin(t*1.11)+.33*sin(t*.64);
  float roll=.012*breath+tilt-.015*nod;
  float yaw=.019*sway+.078*turn;
  float pitch=.014*breath-.105*nod+.023*brow;
  vec2 original=p;
  vec2 nose=p-mix(eyeCenter,mouthCenter,.49);
  if(miaProfile>.5){
    // Registration is anisotropic: perform the inverse rigid motion in
    // portrait pixels, not the phoneme pack. The skull, ears, eye centres
    // and lip anchors share one length-preserving rotation about the neck.
    vec2 source=origin+original*registration;
    const vec2 pivot=vec2(556.,486.);
    float angle=clamp(.72*tilt+.005*breath-.008*nod,-.065,.065);
    vec2 cs=normalize(vec2(1.,angle));
    mat2 inverseRoll=mat2(cs.x,-cs.y,cs.y,cs.x);
    // Only 14 px above the hairline. Limit upward travel as a unit instead
    // of pinning individual rows of hair to the edge of the photograph.
    vec2 travel=vec2(8.*turn+2.*sway,
        clamp(10.*nod+2.*lean+.9*listen-.8*breath,-3.,12.));
    vec2 local=inverseRoll*(source-pivot-travel)+pivot;
    // A slight view-dependent shift in the centre gives the nose depth
    // without the steep slope of a sphere at the contour of the face.
    vec2 bridge=origin+mix(eyeCenter,mouthCenter,.49)*registration;
    local-=vec2(3.2*turn,2.*nod)*hill(local-bridge,vec2(138.,170.));
    float neck=1.-smoothstep(503.,619.,source.y);
    p=(mix(source,local,neck)-origin)/registration;
  }else{
    float depth=170.*sqrt(max(.035,1.-dot((h+vec2(0.,111.))/vec2(222.,308.),(h+vec2(0.,111.))/vec2(222.,308.))))+39.*hill(nose,vec2(34.,55.));
    p-=h*(.057*lean)+vec2(12.*turn,12.*nod);
    p-=head*(vec2(yaw,-pitch)*depth+roll*vec2(-h.y,h.x)+h*.007*listen);
    float shoulders=1.-head;
    p-=vec2(3.5*sway+2.*shoulders*sin(t*1.11-.55),
            -breath*(1.6+4.2*shoulders));
    p.y+=shoulders*h.x*.007*sway;
    vec2 margin=min(original,720.-original);
    p=mix(original,p,smoothstep(vec2(14.),vec2(88.),margin));
  }
  vec2 q=p-mouthCenter;
  p.y-=(miaProfile>.5?2.2:4.)*jaw*hill(q-vec2(0.,53.),vec2(95.,36.));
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
  vec2 faceUV=miaProfile>.5 ? hairSource(origin+p*registration)/photo : uv;
  vec4 skin=texture(face,faceUV);
  // Register the smile lip line to the neutral face before blending.
  float lipArea=hill(p-(mouthCenter-vec2(0.,14.)),vec2(86.,47.));
  vec2 delta=vec2(.16*(p.x-mouthCenter.x),-10.)*lipArea;
  // Mia has a registered smile frame. Other packs carry larger pose changes;
  // keep their own closed lips and let the cheeks carry the smile.
  vec2 lipUV=(p-delta*mouthSmile*miaProfile)/720.;
  vec4 lips=mix(texture(fromLip,lipUV),texture(toLip,lipUV),blend);
  lips=mix(lips,texture(happy,lipUV+delta/720.),mouthSmile*miaProfile);
  if(miaProfile>.5){
    // Keep the studio brow, bridge and cheek texture through a blink.
    // Follow the upper lid down to the lash line, not a dissolve through
    // two portraits. The closed lashes in the 720 pack are slightly lower.
    vec2 lid=vec2(eye.x,eye.y+.076*eye.x);
    vec2 mask=(lid-vec2(0.,3.))/vec2(50.,28.);
    float edge=mix(-14.,7.,blink);
    float cover=(1.-smoothstep(edge-2.,edge+3.,lid.y))*
                (1.-smoothstep(.46,1.,dot(mask,mask)));
    vec2 closed=p+vec2(-5.,11.-edge);
    skin=mix(skin,texture(eyes,closed/720.),cover*smoothstep(0.,.32,blink));
    // The corners of the resting smile must stay inside the feather.
    // Exclude the nose and jaw from changes in aperture.
    vec2 lipMask=(p-mouthCenter)/vec2(84.,56.);
    return mix(skin,lips,1.-smoothstep(.58,1.,dot(lipMask,lipMask)));
  }
  skin=mix(skin,texture(eyes,uv),blink*(1.-smoothstep(.5,1.,dot(e,e))));
  return mix(skin,lips,1.-smoothstep(.48,1.,dot(l,l)));
}
void main(){
  vec2 pixel=FlutterFragCoord().xy;
  if(miaProfile>.5){
    float scale=studioSize.y/min(size.x,size.y);
    vec2 world=(pixel-vec2(.5*size.x,size.y))*scale+vec2(0.,studioSize.y);
    vec2 source=studioSource(world);
    if(world.y<0. || abs(world.x)>701.){
      fragColor=vec4(0.);
    }else if(source.y>=620.){
      // Below the neck skip the phoneme, blink and expression texture reads.
      fragColor=garment(world,source);
    }else{
      fragColor=portrait((source-origin)/registration);
    }
  }else{
    fragColor=portrait(pixel/size*660.0+vec2(30.,18.));
  }
}
