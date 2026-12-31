#include <metal_stdlib>
using namespace metal;

// The plate contains scene-linear Cycles radiance encoded as log2(1+64L)/10.
// Geometry, light fraction, cloud density and the film table are data, never sRGB.
struct SceneFrame {
    float4 crop;
    float4 phase;          // ripple phase, prior phase, seconds, cloud cover
    float4 sampleOffset;   // pixel jitter, external translation delta, history valid
    float4 light;          // projected disc x/y, sky advection, lunar
    float4 quality;        // detail, exposure for dark appearance, history, motion blur
    float4 response;       // age of last interaction, full lighting, reserved
};
constexpr sampler edge(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler tile(coord::normalized, address::repeat, filter::linear);
static half3 decode(half3 value) { return (exp2(value * 10.h)-1.h)/64.h; }
static half luminance(half3 v) { return dot(v,half3(.2126h,.7152h,.0722h)); }
// Both offsets advance by whole tile counts in 32 seconds. A second
// oblique train breaks up the pattern without a per-fragment Fourier sum.
static half4 swell(texture2d<half,access::sample> reservoir, float2 uv, float t) {
    float loop=t*.159154943f;
    half4 m=reservoir.sample(tile,uv*float2(1.74,6.5)+float2(loop,-loop));
    half4 n=reservoir.sample(tile,float2(uv.x*2.41+uv.y*.27,uv.y*11.5-uv.x*.22)+float2(-loop,loop));
    return mix(m,n,.32h);
}

kernel void resolveScenicFrame(texture2d<half,access::sample> art [[texture(0)]],
                               texture2d<half,access::sample> past [[texture(1)]],
                               texture2d<half,access::write> next [[texture(2)]],
                               texture2d<half,access::write> output [[texture(3)]],
                               texture2d<half,access::sample> geo [[texture(4)]],
                               texture3d<half,access::sample> film [[texture(5)]],
                               texture2d<half,access::sample> cloud [[texture(6)]],
                               texture2d<half,access::sample> reservoir [[texture(7)]],
                               constant SceneFrame& f [[buffer(0)]],
                               uint2 p [[thread_position_in_grid]]) {
    if (p.x>=output.get_width() || p.y>=output.get_height()) return;
    float2 pixel=1.f/float2(output.get_width(),output.get_height());
    float2 st=(float2(p)+.5f)*pixel;
    float2 base=st*f.crop.xy+f.crop.zw, footprint=pixel*f.crop.xy;
    half4 mask=geo.sample(edge,base);
    float water=float(mask.a);
    bool lake=water>.001f;
    bool valid=f.sampleOffset.w>0;
    float2 now=0, delta=0;
    half4 surface=half4(.5h,.5h,.15h,.5h);
    float response=0;
    if(lake){
        surface=swell(reservoir,base,f.phase.x);
        float2 range=water*float2(.006f,.0042f);
        now=(float2(surface.rg)-.5f)*range;
        if(valid) delta=(float2(surface.rg)-float2(swell(reservoir,base,f.phase.y).rg))*range;
        // Only the age reaches the renderer. No location or gesture identity
        // is collected. A soft ring moves through the reflected light.
        if(f.response.x>0 && f.response.x<1.6f && f.response.y>0) {
            float age=f.response.x;
            float radius=length((base-float2(f.light.x,.73f))*float2(.78f,2.4f));
            float r=radius-.23f*age;
            response=exp2(-r*r*390)*sin(r*89)*smoothstep(0.f,.18f,age)*(1-smoothstep(.40f,1.6f,age));
            now.y+=response*.001f*water;
        }
    }
    float2 source=base+now;
    bool temporal=f.quality.z>0;
    half4 plate=art.sample(edge,source+(temporal ? f.sampleOffset.xy*footprint : float2(0)));
    half3 c=plate.rgb;
    float2 motion=delta/f.crop.xy+float2(0,f.sampleOffset.z);
    float2 velocity=motion/pixel;
    bool shutter=valid && f.quality.w>0 && dot(velocity,velocity)>.4225f;
    // Clamp history in the original logarithmic encoding. Monotonic encoding
    // preserves component bounds while halving the history footprint. A
    // stationary terrain sample needs no reprojection or moving-edge clamp.
    half id=.5h+.5h*(mask.r-mask.g);
    half3 lo=c,hi=c;
    half3 glow=0;
    if((lake && temporal && valid) || shutter || (f.quality.x>0 && max(c.x,max(c.y,c.z))>.56h)) {
        half3 a=art.sample(edge,source-float2(footprint.x,0)).rgb;
        half3 b=art.sample(edge,source+float2(footprint.x,0)).rgb;
        half3 d=art.sample(edge,source-float2(0,footprint.y)).rgb;
        half3 e=art.sample(edge,source+float2(0,footprint.y)).rgb;
        lo=min(c,min(min(a,b),min(d,e)));
        hi=max(c,max(max(a,b),max(d,e)));
        if(f.quality.x>0 && max(hi.x,max(hi.y,hi.z))>.59h) {
            glow=max(.25h*(decode(a)+decode(b)+decode(d)+decode(e))-.94h,half3(0));
        }
    }
    if(temporal && valid){
        float2 prev=st+delta/f.crop.xy;
        half4 old=past.sample(edge,prev);
        // A change from water to shoreline must never draw the old surface.
        if(abs(old.a-id)<.038h && all(prev>pixel) && all(prev<1.f-pixel)){
            half reject=smoothstep(.012h,.080h,abs(luminance(old.rgb-c)));
            c=mix(c,lake ? clamp(old.rgb,lo,hi) : old.rgb,.70h*(1.h-reject));
        }
    }
    next.write(half4(c,id),p);
    c=decode(c);
    if(shutter){
        float2 offset=motion*f.crop.xy*min(.18f/(30.f*f.phase.z),2.5f/length(velocity));
        half3 l=art.sample(edge,source-offset).rgb;
        half3 r=art.sample(edge,source+offset).rgb;
        c=.5h*c+.25h*(decode(clamp(l,lo,hi))+decode(clamp(r,lo,hi)));
    }
    half lunar=half(f.light.w), cover=half(f.phase.w);
    half3 lightColor=mix(half3(1,.69,.36),half3(.49,.68,1),lunar);
    half shadow=cloud.sample(tile,float2(base.x*.81f-f.light.z,base.y*.67f+float(mask.b)*.43f)).r;
    half direct=1.h-(.42h*cover+.24h*shadow)*plate.a*(1.h-.60h*lunar);
    c*=direct;
    if(lake) {
        float2 reflected=float2(source.x,1.f-source.y);
        float2 sky=(reflected-f.crop.zw)/f.crop.xy;
        half clouds=cloud.sample(tile,float2(sky.x-f.light.z,sky.y/.24f)).r;
        half2 slope=2.h*surface.rg-1.h;
        half nv=clamp(.2696h+.18h*slope.y+.06h*slope.x,.15h,.46h);
        half rim=1.h-nv, r2=rim*rim;
        half fresnel=.0204h+.9796h*r2*r2*rim;
        float2 dr=reflected-f.light.xy;
        float dx=dr.x+float(slope.x)*.46f;
        float dy=dr.y+float(slope.y)*.092f;
        float width=.011f+float(surface.b)*.119f+.139f*abs(dy);
        float lobe=dx*dx/(width*width)+dy*dy*38.f;
        half streak=half(exp2(-lobe));
        half crest=smoothstep(.28h,.78h,surface.a);
        half reach=mix(.45h,1.45h,crest)*(.18h/max(.09h,surface.b));
        // Narrow secondary lobe for the small fraction of wave facets
        // whose normals point at the source. Filter the crest across several
        // texels to keep high frequency sparkle stable as the sun travels.
        half facet=smoothstep(.115h,.40h,abs(slope.y));
        half glint=streak*streak*facet;
        half spec=(streak+glint*3.h)*reach*(1.h-.69h*cover)*mix(9.h,2.9h,lunar);
        // Copper under daylight, pale blue at night. Retain the terrain's
        // ray-traced shoreline and deepen the cool, transmitted water color.
        half3 transmit=mix(half3(.63,.97,1.09),half3(.74,1.13,1.43),lunar);
        c*=mix(half3(1),transmit,mask.a*(1.h-fresnel));
        half halo=half(f.quality.x)*.16h*half(exp2(-.22f*lobe));
        c+=lightColor*mask.a*fresnel*max(0.h,clouds*.11h+spec+halo+half(response)*.22h);
    } else {
        // Depth-dependent aerial perspective. Mask the sky independently
        // so the falloff tracks the actual ridge instead of a horizontal band.
        half distance=smoothstep(.36h,.95h,mask.b);
        float2 toSun=(base-f.light.xy)*float2(1,2.02);
        half halo=half(exp2(-dot(toSun,toSun)*12.f));
        // Project cloud occlusion away from the disc into the mountain mist.
        // This reuses the wind field that moves across the lake.
        if (f.response.y > 0 && toSun.y > 0 && distance > .02h) {
            float ray=toSun.x*rsqrt(dot(toSun,toSun)+.005f);
            half gaps=cloud.sample(tile,float2(.71f*ray-f.light.z,.57f)).r;
            half beam=distance*halo*(1.h-cover)*(1.h-smoothstep(.02h,.43h,gaps));
            c+=beam*lightColor*mix(.20h,.016h,lunar);
        }
        half3 haze=mix(half3(.27,.42,.50),lightColor,halo);
        half fog=distance*(1.h-mask.g)*(1.h-cover*.48h)*mix(.086h,.024h,lunar);
        c=mix(c,haze,fog);
        c+=lightColor*halo*(.044h+.28h*mask.g)*direct*mix(1.h,.28h,lunar);
    }
    // The far ridge borrows the sky's light. Protect foreground texture and
    // keep the lake's highlights separate from the existing shadow response.
    half air=smoothstep(.28h,.93h,mask.b)*(1.h-mask.g)*(1.h-mask.a);
    half3 ambient=mix(half3(.48h,.65h,.66h),half3(.08h,.16h,.23h),lunar);
    half veil=air*(1.h-saturate(luminance(c)))*mix(.052h,.024h,lunar);
    c=mix(c,ambient,veil);
    half edgeLight=mask.a*smoothstep(.49h,.87h,surface.b)*direct;
    c+=edgeLight*lightColor*mix(.033h,.009h,lunar);
    c+=min(glow,half3(3))*.048h;
    float3 lut=clamp(log2(1.f+64.f*float3(max(c,0.h)))*.1f,0.f,1.f);
    // The 32^3 Blender AgX table includes the output transfer. Destination
    // is BGRA8Unorm tagged sRGB, so no second gamma conversion occurs.
    half3 mapped=film.sample(edge,(lut*31.f+.5f)/32.f).rgb;
    mapped=mix(half3(luminance(mapped)),mapped,1.23h);
    mapped=saturate((mapped-.48h)*1.075h+.48h);
    mapped=mix(mapped, max(mix(half3(luminance(mapped)),mapped,.97h)-mix(.065h,.013h,lunar),0.h),half(f.quality.y));
    output.write(half4(mapped,1),p);
}
