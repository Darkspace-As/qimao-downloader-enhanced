// MaoFan icon resources, resampled from the user's selected artwork (192px color-quantized transfer copy of the final red-background upload).
import {readFileSync,writeFileSync} from 'node:fs';
const alphabet="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const lb=[3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258],le=[0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0],db=[1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577],de=[0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13];
function decode(s){const a=[];let v=0,n=0;for(const c of s){if(c==="=")break;const x=alphabet.indexOf(c);if(x<0)throw Error("base64");v=(v<<6)|x;n+=6;if(n>=8){n-=8;a.push((v>>>n)&255)}}return Uint8Array.from(a)}
function crc32(a){let c=0xffffffff;for(const v of a){c^=v;for(let k=0;k<8;k++)c=(c>>>1)^((c&1)?0xedb88320:0)}return (c^0xffffffff)>>>0}
function inflate(input){let pos=0;const out=[];function bit(){if(pos>=input.length*8)throw Error("EOF");return (input[pos>>3]>>(pos++&7))&1}function bits(n){let v=0;for(let i=0;i<n;i++)v|=bit()<<i;return v}function symbol(){let c=0;for(let n=1;n<=9;n++){c=(c<<1)|bit();if(n===7&&c<=23)return 256+c;if(n===8){if(c>=48&&c<=191)return c-48;if(c>=192&&c<=199)return c-192+280}if(n===9&&c>=400&&c<=511)return c-400+144}throw Error("bad symbol")}let final;do{final=bit();const t=bits(2);if(t===0){pos=(pos+7)&~7;const n=bits(16),check=bits(16);if((n^check)!==65535)throw Error("bad stored block");for(let i=0;i<n;i++)out.push(bits(8));continue}if(t!==1)throw Error("not fixed");while(true){const v=symbol();if(v<256)out.push(v);else if(v===256)break;else{const k=v-257,l=lb[k]+bits(le[k]);let d=0;for(let i=0;i<5;i++)d=(d<<1)|bit();const dist=db[d]+bits(de[d]);if(!dist||dist>out.length||out.length+l>192*192)throw Error("invalid length");for(let i=0;i<l;i++)out.push(out[out.length-dist])}}}while(!final);return Uint8Array.from(out)}
function be32(x){return [x>>>24&255,x>>>16&255,x>>>8&255,x&255]}
function le16(x){return [x&255,x>>>8&255]}
function le32(x){return [x&255,x>>>8&255,x>>>16&255,x>>>24&255]}
function concat(...a){let o=new Uint8Array(a.reduce((n,x)=>n+x.length,0)),i=0;for(const x of a){o.set(x,i);i+=x.length}return o}
function chunk(name,data){const p=concat(Array.from(name,c=>c.charCodeAt(0)),data);return concat(be32(data.length),p,be32(crc32(p)))}
function zlibRle(data){const out=[0x78,0x01];let acc=0,nb=0;function bits(v,n){acc|=v<<nb;nb+=n;while(nb>=8){out.push(acc&255);acc>>>=8;nb-=8}}function rev(v,n){let r=0;while(n--){r=(r<<1)|(v&1);v>>>=1}return r}function sym(v){let c,n;if(v<=143){c=v+48;n=8}else if(v<=255){c=v-144+400;n=9}else if(v<=279){c=v-256;n=7}else{c=v-280+192;n=8}bits(rev(c,n),n)}bits(1,1);bits(1,2);for(let i=0;i<data.length;){let best=0,dist=0;for(const d of [1,3]){if(i<d)continue;let l=0;while(l<258&&i+l<data.length&&data[i+l]===data[i+l-d])l++;if(l>best){best=l;dist=d}}if(best>=4){let k=lb.length-1;while(lb[k]>best)k--;sym(257+k);bits(best-lb[k],le[k]);bits(rev(dist-1,5),5);i+=best}else{sym(data[i]);i++}}sym(256);if(nb)out.push(acc&255);let a=1,b=0;for(const v of data){a=(a+v)%65521;b=(b+a)%65521}return concat(out,be32((b<<16)|a))}
const source=JSON.parse(readFileSync('assets/maofan-icon-preview.json','utf8'));
const indices=inflate(decode(source.packed)),pal=decode(source.palette);
if(indices.length!==36864||crc32(indices)!==source.pixelCrc)throw Error('pixel integrity');
function extendEdge(indices,pal){
 const n=192,original=indices.slice(),mask=new Uint8Array(n*n),queue=[];
 const pale=i=>{const k=original[i]*3;return pal[k]>210&&pal[k+1]>160&&pal[k+2]>145};
 const red=i=>{const k=original[i]*3;return pal[k]>200&&pal[k]-pal[k+1]>75&&pal[k]-pal[k+2]>75};
 const push=i=>{if(!mask[i]&&pale(i)){mask[i]=1;queue.push(i)}};
 for(let i=0;i<n;i++){push(i);push((n-1)*n+i);push(i*n);push(i*n+n-1)}
 for(let q=0;q<queue.length;q++){let i=queue[q],x=i%n,y=Math.floor(i/n);if(x>0)push(i-1);if(x<n-1)push(i+1);if(y>0)push(i-n);if(y<n-1)push(i+n)}
 if(queue.length<100||queue.length>10000)throw Error("unexpected outer border extent");
 for(const i of queue){const x=i%n,y=Math.floor(i/n);let found=false;
   for(let step=1;step<=96;step++){const t=step/96,xx=Math.round(x+(95.5-x)*t),yy=Math.round(y+(95.5-y)*t),j=yy*n+xx;if(red(j)){indices[i]=original[j];found=true;break}}
   if(!found)throw Error("no red edge sample");
 }
 for(let i=0;i<n*n;i++){if(!mask[i]&&indices[i]!==original[i])throw Error("foreground modified")}
 for(let i=0;i<n;i++){for(const j of [i,(n-1)*n+i,i*n,i*n+n-1]){const k=indices[j]*3;if(!(pal[k]-pal[k+1]>75&&pal[k]-pal[k+2]>75))throw Error("edge not red")}}
 return queue.length;
}
extendEdge(indices,pal);
function png(size){const data=new Uint8Array(size*(1+size*3));for(let y=0;y<size;y++){const fy=Math.max(0,Math.min(191,(y+.5)*192/size-.5)),y0=Math.floor(fy),y1=Math.min(191,y0+1),wy=fy-y0;let i=y*(1+size*3);data[i++]=1;const prev=[0,0,0];for(let x=0;x<size;x++){const fx=Math.max(0,Math.min(191,(x+.5)*192/size-.5)),x0=Math.floor(fx),x1=Math.min(191,x0+1),wx=fx-x0;for(let c=0;c<3;c++){const v=Math.round((1-wy)*((1-wx)*pal[indices[y0*192+x0]*3+c]+wx*pal[indices[y0*192+x1]*3+c])+wy*((1-wx)*pal[indices[y1*192+x0]*3+c]+wx*pal[indices[y1*192+x1]*3+c]));data[i++]=(v-prev[c]+256)&255;prev[c]=v}}}return concat([137,80,78,71,13,10,26,10],chunk("IHDR",concat(be32(size),be32(size),[8,2,0,0,0])),chunk("IDAT",zlibRle(data)),chunk("IEND",[]))}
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
const cache=new Map();for(const [path,size] of Object.entries(mappings)){if(!cache.has(size))cache.set(size,png(size));writeFileSync(path,cache.get(size));}
const win=png(256);writeFileSync('windows/runner/resources/app_icon.ico',concat([0,0,1,0,1,0,0,0,0,0],le16(1),le16(32),le32(win.length),le32(22),win));
