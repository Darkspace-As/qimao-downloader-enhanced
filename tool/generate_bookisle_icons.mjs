// Original BookIsle asset generator. Run from repository root with Node.js 20+.
import { writeFileSync } from 'node:fs';
function colorAt(x,y){const bg=[23,Math.round(91+20*(1-y/1024)),Math.round(84+17*(1-y/1024))];const dx=Math.abs(x-512),t=1-dx/300;const curve=v=>v*v*(3-2*v);if(dx<333&&y>312-28*curve(Math.max(0,t))&&y<710+36*curve(Math.max(0,t))) { /* cover behind pages, evaluated below */ }if(dx<300&&dx>8){const top=281+54*curve(t),bottom=653+56*curve(t);if(y>=top&&y<=bottom){const page=x<512?[248,247,234]:[238,244,230];if(x>512&&x>650&&x<717&&y>top-1&&y<top+155){const yy=y-top;if(yy<124+Math.abs(x-683)*.9)return [238,171,112]}if(dx<22)return [205,222,208];if(dx>70&&dx<245&&Math.abs(y-(top+133))<5&&x<512)return [169,192,178];if(dx>70&&dx<220&&Math.abs(y-(top+199))<5&&x<512)return [169,192,178];return page}}if(dx<=8&&y>334&&y<710)return [184,213,198];if(dx<333&&y>312-28*curve(Math.max(0,t))&&y<710+36*curve(Math.max(0,t)))return [11,66,62];return bg}
function crc32(a){let c=0xffffffff;for(const v of a){c^=v;for(let k=0;k<8;k++)c=(c>>>1)^((c&1)?0xedb88320:0);}return (c^0xffffffff)>>>0}
function be32(x){return [(x>>>24)&255,(x>>>16)&255,(x>>>8)&255,x&255]}
function le16(x){return [x&255,x>>>8&255]}
function le32(x){return [x&255,x>>>8&255,x>>>16&255,x>>>24&255]}
function concat(...arrays){const out=new Uint8Array(arrays.reduce((n,a)=>n+a.length,0));let i=0;for(const a of arrays){out.set(a,i);i+=a.length}return out}
function chunk(name,bytes){const n=Array.from(name,c=>c.charCodeAt(0));const payload=concat(n,bytes);return concat(be32(bytes.length),payload,be32(crc32(payload)))}
function zlibRle(data){const out=[0x78,0x01];let acc=0,nb=0;function bits(v,n){acc|=v<<nb;nb+=n;while(nb>=8){out.push(acc&255);acc>>>=8;nb-=8}}function rev(v,n){let r=0;for(let i=0;i<n;i++){r=r*2+(v&1);v>>>=1}return r}function sym(n){let code,len;if(n<=143){code=n+48;len=8}else if(n<=255){code=n-144+400;len=9}else if(n<=279){code=n-256;len=7}else{code=n-280+192;len=8}bits(rev(code,len),len)}const lb=[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258],le=[0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0];bits(1,1);bits(1,2);for(let i=0;i<data.length;){let l=0;if(i>=3){while(l<258&&i+l<data.length&&data[i+l]===data[i+l-3])l++}if(l>=4){let k=lb.length-1;while(lb[k]>l)k--;sym(257+k);bits(l-lb[k],le[k]);bits(rev(2,5),5);i+=l}else{sym(data[i]);i++}}sym(256);if(nb)out.push(acc&255);let a=1,b=0;for(const v of data){a=(a+v)%65521;b=(b+a)%65521}return concat(out,be32((b<<16)|a))}
function png(size){const data=new Uint8Array(size*(1+3*size));for(let y=0;y<size;y++){let i=y*(1+3*size)+1;for(let x=0;x<size;x++){let r=0,g=0,b=0;for(const sy of [.25,.75])for(const sx of [.25,.75]){const c=colorAt((x+sx)*1024/size,(y+sy)*1024/size);r+=c[0];g+=c[1];b+=c[2]}data[i++]=Math.round(r/4);data[i++]=Math.round(g/4);data[i++]=Math.round(b/4)}}return concat([137,80,78,71,13,10,26,10],chunk("IHDR",concat(be32(size),be32(size),[8,2,0,0,0])),chunk("IDAT",zlibRle(data)),chunk("IEND",[]))}
const mappings = {
  "android/app/src/main/res/mipmap-hdpi/ic_launcher.png": 72,
  "android/app/src/main/res/mipmap-hdpi/launcher_icon.png": 72,
  "android/app/src/main/res/mipmap-mdpi/ic_launcher.png": 48,
  "android/app/src/main/res/mipmap-mdpi/launcher_icon.png": 48,
  "android/app/src/main/res/mipmap-xhdpi/ic_launcher.png": 96,
  "android/app/src/main/res/mipmap-xhdpi/launcher_icon.png": 96,
  "android/app/src/main/res/mipmap-xxhdpi/ic_launcher.png": 144,
  "android/app/src/main/res/mipmap-xxhdpi/launcher_icon.png": 144,
  "android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png": 192,
  "android/app/src/main/res/mipmap-xxxhdpi/launcher_icon.png": 192,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png": 1024,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@1x.png": 20,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@2x.png": 40,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-20x20@3x.png": 60,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@1x.png": 29,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@2x.png": 58,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-29x29@3x.png": 87,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@1x.png": 40,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@2x.png": 80,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-40x40@3x.png": 120,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-50x50@1x.png": 50,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-50x50@2x.png": 100,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-57x57@1x.png": 57,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-57x57@2x.png": 114,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@2x.png": 120,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-60x60@3x.png": 180,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-72x72@1x.png": 72,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-72x72@2x.png": 144,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@1x.png": 76,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-76x76@2x.png": 152,
  "ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-83.5x83.5@2x.png": 167,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_1024.png": 1024,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_128.png": 128,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_16.png": 16,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_256.png": 256,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_32.png": 32,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png": 512,
  "macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_64.png": 64,
  "web/icons/Icon-192.png": 192,
  "web/icons/Icon-512.png": 512,
  "web/icons/Icon-maskable-192.png": 192,
  "web/icons/Icon-maskable-512.png": 512,
  "assets/logo.png": 512,
  "web/favicon.png": 32
};
const cache = new Map();
for(const [path,size] of Object.entries(mappings)){if(!cache.has(size))cache.set(size,png(size));writeFileSync(path,cache.get(size));}
const win=png(256);writeFileSync('windows/runner/resources/app_icon.ico',concat([0,0,1,0,1,0,0,0,0,0],le16(1),le16(32),le32(win.length),le32(22),win));
