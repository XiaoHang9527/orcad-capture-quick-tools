// Original Quick Tools artwork. node build_toolbar_icons.cjs [preview.png [vector.png]]
// No runtime dependency. The 24-unit vector source is sampled on an 8x8
// subpixel grid at each final size, never resized from an existing bitmap.
'use strict';
const fs = require('node:fs'), path = require('node:path'), zlib = require('node:zlib');
const ids = 'help ncadd ncremove offpage pins allpins title page allpages numbers accumulate fix replace navigate locate similar settings inspect refmap bom'.split(' ');
const colors = ['ffffff','29496a','1b78e4','dcedff','009771','db4360','7852c8','eae4ff','4b6889'];
const [white,ink,blue,ice,green,red,violet,lilac,grey] = colors.map((_, i) => i + 1);
const rgb = hex => hex.match(/../g).map(v => parseInt(v,16));
const swatches = [[0,0,0], ...colors.map(rgb)];
const bg = rgb('f5f8fc'), mask = rgb('d4d4d4');
const hex = c => c.map(v=>Math.round(v).toString(16).padStart(2,'0')).join('').toUpperCase();

function draw(id, size) {
    const aa = 8, side = size*aa, pixels = new Uint8Array(side*side);
    const scale = side/24, weight = size===16 ? 1.91 : 1.68;
    function fill(c,x0,y0,x1,y1,inside) {
        for (let k=Math.max(0,Math.floor(y0*scale)); k<Math.min(y1*scale,side); k++)
            for (let j=Math.max(0,Math.floor(x0*scale)); j<Math.min(x1*scale,side); j++)
                if (inside((j+.5)/scale,(k+.5)/scale)) pixels[k*side+j]=c;
    }
    function disk(x,y,r,c) {
        fill(c,x-r,y-r,x+r,y+r,(i,j)=>(i-x)**2+(j-y)**2<=r*r);
    }
    function line(c, points, w=weight) {
        for (let n=2;n<points.length;n+=2) {
            const [x,y,u,v]=points.slice(n-2,n+2), dx=u-x, dy=v-y, len=dx*dx+dy*dy, r=w/2;
            fill(c,Math.min(x,u)-r,Math.min(y,v)-r,Math.max(x,u)+r,Math.max(y,v)+r,(i,j)=>{
                const t = Math.max(0,Math.min(1,((i-x)*dx+(j-y)*dy)/(len||1)));
                return (i-x-t*dx)**2+(j-y-t*dy)**2<=r*r;
            });
        }
    }
    function curve(c,p,w=weight) {
        const a=[];
        for (let i=0;i<=18;i++) {
            const t=i/18,u=1-t;
            for (let j=0;j<2;j++) a.push(p[j]*u**3+3*p[2+j]*t*u*u+3*p[4+j]*t*t*u+p[6+j]*t**3);
        }
        line(c,a,w);
    }
    function box(x,y,u,v,r,c) {
        fill(c,x,y,u,v,(i,j)=>Math.max(x+r-i,i-u+r,0)**2+Math.max(y+r-j,j-v+r,0)**2<=r*r);
    }
    function panel(x,y,u,v,r,c,f=white,w=weight) {
        const h=w/2;
        box(x-h,y-h,u+h,v+h,r+h,c);
        box(x+h,y+h,u-h,v-h,Math.max(0,r-h),f);
    }
    const ring=(x,y,r,c,f=white,w=weight)=>{ disk(x,y,r+w/2,c); disk(x,y,r-w/2,f); };
    function badge(kind,c) {
        disk(17,17,6.65,0);disk(17,17,5.6,c);
        if (kind==='plus'||kind==='minus') {
            line(white,[14.4,17,19.6,17],1.85);
            if (kind==='plus') line(white,[17,14.4,17,19.6],1.85);
        } else if (kind==='check') line(white,[14.2,17,16.2,19,19.9,15],1.85);
        else if (kind==='arrow'){
            line(white,[14,17,19.5,17],1.75);line(white,[17.2,14.7,19.7,17,17.2,19.3],1.75);
        } else throw Error(kind);
    }
    const multi=id==='allpages'||id==='allpins';
    switch (id) {
    case 'help':
        ring(12,12,9.5,blue,ice);
        curve(blue,[8.7,9.3,9.1,5.3,15.5,5.2,15.2,9.4],2.2);
        curve(blue,[15.2,9.4,15,11.4,12,11.6,12,13.8],2.2);
        disk(12,17.25,1.26,blue);
        break;
    case 'ncadd': case 'ncremove':
        // A no-connect cross with an add/remove status badge.
        panel(2.5,3.5,18.5,18.5,2.6,ink);
        line(blue,[6,12,11.1,6.9],1.95);
        line(blue,[6,6.9,11.1,12],1.95);
        badge(id==='ncadd'?'plus':'minus', id==='ncadd'?green:red);
        break;
    case 'offpage':
        line(blue,[2,3.5,14,3.5,17.5,7,14,10.5,2,10.5,2,3.5]);
        line(blue,[18,7,22,7]);
        line(ink,[22,13.5,10,13.5,6.5,17,10,20.5,22,20.5,22,13.5]);
        line(ink,[2,17,6,17]);
        break;
    case 'pins': case 'allpins': {
        if (multi) panel(8,2,20,14,2.1,violet,lilac);
        const x=multi?3.5:5, y=multi?6:4, a=multi?violet:ink;
        for(let i=0;i<3;i++) {
            const p=2.5+i*3.5;
            line(a,[x+p,y-2,x+p,y+14]);
            line(a,[x-2,y+p,x+14,y+p]);
        }
        panel(x,y,x+12,y+12,2,a,multi?lilac:ice);
        disk(x+3.5,y+3.5,1.1,a);
        disk(17,17,7,0);panel(12.5,12.5,21.5,21.5,1.6,green,white,1.8);
        line(green,[13,16,21,16],1.5);line(green,[16,16,16,21],1.5);
        break;
    }
    case 'title':
        panel(2,4.5,22,19.5,1.9,ink);
        line(grey,[5.7,8.5,13,8.5],1.55);
        line(grey,[5.7,11.7,8,11.7],1.55);
        panel(11.5,13,22,19.5,1.2,blue,ice);
        line(blue,[15.5,13.3,15.5,19],1.55);
        break;
    case 'page': case 'allpages': {
        if (multi) panel(7,2,20,17,2.4,violet,lilac);
        const x=multi?3:4,y=multi?5:2.5,c=multi?violet:ink;
        panel(x,y,x+14,20.7,2.3,c);
        line(c,[x+4,y+4.8,x+10,y+4.8],1.7);
        line(c,[x+4,y+8.5,x+7,y+8.5],1.7);
        badge('check',multi?violet:blue);
        break;
    }
    case 'numbers':
        panel(4,2.4,20,21.6,2.6,ink,white);
        for(const p of [10,14]) line(blue,[p+.8,7,p-.8,17],1.8);
        for(const p of [10,14]) line(blue,[7.8,p,16.2,p],1.8);
        break;
    case 'accumulate': case 'replace':
        panel(3.5,4,18.5,21,2.4,ink);
        panel(7.5,2,14.5,6,1.6,ink,ice,1.6);
        line(grey,[7.5,10.9,13,10.9],1.7);
        line(grey,[7.5,14.5,10,14.5],1.7);
        badge(id==='accumulate'?'plus':'arrow',id==='accumulate'?green:blue);
        break;
    case 'fix':
        line(ink,[7.8,18.8,2.5,13.5,2.5,4,12,4,16,8]);
        ring(7,8.5,1.25,ink,ice,1.4);
        line(blue,[10,21,13.8,20.3,22,12,18.9,8.9,10.7,17.1,10,21]);
        line(blue,[16.5,11.6,19.3,14.4],1.6);
        break;
    case 'navigate':
        line(ink,[5,18,5,5,18,5]);
        for (const [x,y] of [[5,18],[5,5],[18,5]]) panel(x-2.4,y-2.4,x+2.4,y+2.4,1.1,ink,ice);
        line(blue,[17.4,17.4,21.5,21.5],2.3);
        ring(13.8,13.8,4.45,blue,ice,2);
        break;
    case 'locate':
        disk(12,12,8.9,ink); disk(12,12,8.9-weight,ice);
        for (const p of [[1.7,12,6,12],[18,12,22.3,12],[12,1.7,12,6],[12,18,12,22.3]]) line(blue,p);
        disk(12,12,3.5,blue);disk(12,12,1.5,white);
        break;
    case 'similar':
        panel(2.4,3.2,15.6,15.8,2,ink,ice);
        panel(8.4,8.3,21.6,20.9,2,violet,lilac);
        line(violet,[12,13,18,13]);line(violet,[12,16.5,18,16.5]);
        break;
    case 'inspect':
        line(ink,[4,18,4,5,18,5,18,9]);
        for(const [x,y] of [[4,18],[4,5],[18,5]]) disk(x,y,2.5,ink);
        line(green,[8,15.5,12.5,20,21.5,11],2.8);
        break;
    case 'refmap':
        panel(2.5,3.5,21.5,20.5,2,ink,ice);
        line(blue,[6,9,17,9,14.5,6.5],1.75);
        line(violet,[18,15,7,15,9.5,17.5],1.75);
        break;
    case 'bom':
        panel(3,2.8,18,21.2,1.8,ink);
        line(ink,[3,8,18,8],1.85);line(ink,[8,8,8,21],1.65);
        line(green,[11.4,14.7,15,18.3,22,10.5],2.65);
        break;
    case 'settings': {
        const points=[];
        for(let i=0;i<8;i++)for(const [a,r] of [[-.5,7.75],[-.32,7.75],[-.2,9.8],[.2,9.8],[.32,7.75],[.5,7.75]]){
            const t=(i+a)*Math.PI/4;
            points.push(12+Math.cos(t)*r,12+Math.sin(t)*r);
        }
        line(ink,points,1.6);ring(12,12,3.4,blue,ice);
        break;
    }
    default: throw new Error(id);
    }
    const result=[];
    for (let y=0;y<size;y++)for(let x=0;x<size;x++){
        const sample=[0,0,0];let count=0;
        for(let v=0;v<aa;v++) for(let u=0;u<aa;u++){
            const index=pixels[(y*aa+v)*side+x*aa+u];
            if(index) {count++;for(let c=0;c<3;c++)sample[c]+=swatches[index][c];}
        }
        const composite=back=>sample.map((v,c)=>Math.round((v+back[c]*(aa*aa-count))/(aa*aa)));
        result.push(count<=2?null:composite(bg).concat(composite(mask)));
    }
    return result;
}

// Joint palette preserves anti-aliasing on both D4D4D4 (Win32) and F5F8FC
// (Tk). Reserve "." for transparent pixels and avoid Tcl special characters.
const codes='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-+!%*=,/:@?~^';
const tiles=ids.flatMap(id=>[16,24].map(size=>({id,size,colors:draw(id,size)})));
const freq=new Map();
for(const tile of tiles)for(const c of tile.colors)if(c) {
    const k=hex(c), entry=freq.get(k)||{c,w:0};
    entry.w++;freq.set(k,entry);
}
const items=[...freq.values()];
const norm=(a,b)=>a.reduce((sum,v,i)=>sum+(v-b[i])**2,0);
const palette=[items.reduce((a,b)=>a.w>b.w?a:b).c];
function nearest(item) {
    item.d=Infinity;
    for(let k=0;k<palette.length;k++) {
        const d=norm(item.c,palette[k]);
        if(d<item.d){item.d=d;item.k=k;}
    }
}
while(palette.length<codes.length) {
    let best=0, candidate;
    for (const item of items) {
        nearest(item);
        const score=item.d*Math.sqrt(item.w);
        if(score>best) {best=score;candidate=item.c;}
    }
    if (!candidate) break;
    palette.push(candidate);
}
for(let i=0;i<10;i++) {
    const sums=palette.map(()=>[0,0,0,0,0,0,0]);
    for(const item of items) {
        nearest(item);
        const t=sums[item.k]; t[6]+=item.w;
        for(let n=0;n<6;n++)t[n]+=item.w*item.c[n];
    }
    sums.forEach((t,k)=>{if(t[6])palette[k]=t.slice(0,6).map(x=>x/t[6]);});
}
items.forEach(nearest);
for(const tile of tiles) tile.rows=tile.colors.map(c=>c?codes[freq.get(hex(c)).k]:'.').join('').match(new RegExp('.{'+tile.size+'}','g'));

function makePalette(label, transparent, convert) {
    let s='    variable '+label+' {\n        . '+transparent;
    for (let k=0;k<palette.length;k++) s+=((k+1)%6===0?'\n        ':' ')+codes[k]+' '+hex(convert(palette[k]));
    return s+'\n    }\n';
}
const start='# BEGIN VECTOR ASSETS',end='# END VECTOR ASSETS';
let output=start+'\nnamespace eval ::QuickToolbarIcons {\n    variable Keys {'+ids.join(' ')+'}\n';
output+=makePalette('Palette',hex(mask),v=>v.slice(3).reverse());
output+=makePalette('PhotoPalette',hex(bg),v=>v.slice(0,3));
output+='    variable Pixels\n    array set Pixels {\n';
for(const {id,size,rows} of tiles){
    output+='        '+id+','+size+' {\n';
    for(let j=0;j<size;j+=4) output+='            '+rows.slice(j,j+4).join(' ')+'\n';
    output+='        }\n';
}
output+='    }\n}\n'+end;
const target=path.join(__dirname,'src','OrCADToolbarIcons.tcl');
let source=fs.readFileSync(target,'ascii').replace(/\r\n/g,'\n');
if(!source.includes(start)||!source.includes(end))throw Error('Missing asset markers');
source=source.slice(0,source.indexOf(start))+output+source.slice(source.indexOf(end)+end.length);
fs.writeFileSync(target,source,'ascii');

// Contact sheet from the quantized pixels. Each row shows 24 px enlarged,
// real 24 px, and real 16 px artwork without a desktop or Tk dependency.
function sheet(outputFile,vector) {
    const width=vector?680:760,height=Math.ceil(ids.length/5)*142+8,stride=width*3+1,png=Buffer.alloc(height*stride);
    const dot=(x,y,c)=>png.set(c,y*stride+1+x*3);
    for(let y=0;y<height;y++) for(let x=0;x<width;x++)dot(x,y,bg);
    if(vector) {
        // Render paths directly at 4x for a sharp, text-free overview.
        const order='help ncadd ncremove offpage pins allpins title page allpages numbers fix navigate replace accumulate settings'.split(' ');
        order.forEach((id,index)=>{
            const x0=20+(index%5)*136, y0=20+Math.floor(index/5)*136;
            draw(id,96).forEach((sample,i)=>{
                if(sample)dot(x0+i%96,y0+Math.floor(i/96),sample.slice(0,3));
            });
        });
    } else for(const {id,size,rows} of tiles) {
        const i=ids.indexOf(id),x0=i%5*148+10,y0=Math.floor(i/5)*142+5;
        for(const [dx,dy,m] of (size===16 ? [[90,105,1]] : [[26,4,4],[42,101,1]])) {
            rows.forEach((row,y)=>[...row].forEach((v,x)=>{
                if(v==='.')return;
                const c=palette[codes.indexOf(v)].slice(0,3).map(Math.round);
                for(let j=0;j<m;j++)for(let k=0;k<m;k++)dot(x0+dx+x*m+k,y0+dy+y*m+j,c);
            }));
        }
    }
    function int(v){const b=Buffer.alloc(4);b.writeUInt32BE(v>>>0);return b;}
    function chunk(name,payload) {
        const data=Buffer.concat([Buffer.from(name),payload]);
        let crc=-1;
        for (const byte of data){crc^=byte;for(let i=0;i<8;i++)crc=(crc>>>1)^((crc&1)?0xedb88320:0);}
        return Buffer.concat([int(payload.length),data,int(~crc)]);
    }
    const header=Buffer.concat([int(width),int(height),Buffer.from([8,2,0,0,0])]);
    const file=Buffer.concat([Buffer.from('89504e470d0a1a0a','hex'),chunk('IHDR',header),chunk('IDAT',zlib.deflateSync(png)),chunk('IEND',Buffer.alloc(0))]);
    if(!/\.png$/i.test(outputFile))throw Error('Expected a .png preview file');
    fs.writeFileSync(outputFile,file);
}
if(process.argv[2])sheet(process.argv[2],false);
if(process.argv[3])sheet(process.argv[3],true);
