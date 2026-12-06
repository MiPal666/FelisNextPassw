const fs = require('fs'), vm = require('vm'), assert = require('assert');
const ctx = vm.createContext({});
vm.runInContext(fs.readFileSync(require('path').join(__dirname, '../folders.js'), 'utf8'), ctx);
const root = ctx.rootId;
const folders = [{id:'a',label:'Servers',parentId:root},{id:'b',label:'Linux',parentId:'a'}, {id:'c',label:'Windows',parentId:'a'}, {id:'d',label:'Nested',parentId:'b'}];
const tags = [{id:'a',label:'Server'}, {id:'t2',label:'Unused'}];
const menu = (expanded=[],open=false) => ctx.allScopes(folders,expanded,tags,open);
const range = (m,k,id='',fid='',fav=false,tid='') => JSON.stringify(ctx.scopeRevealRange(m,k,id,fid,fav,tid));
const target=(offset,viewport,count,first,last)=>ctx.scopeScrollTarget(offset,viewport,50,count,first===undefined?null:{first,last});
const cases = {
 'collapsed root keeps nested state':()=>assert.strictEqual(JSON.stringify(ctx.collapseRoot([root,'a','b'])), '["a","b"]'),
 'collapse root immutable':()=>{let a=[root,'a'];ctx.collapseRoot(a);assert.strictEqual(a.length,2)},
 'reopening restores nested state':()=>assert.strictEqual(menu(ctx.toggleBranch(ctx.collapseRoot([root,'a']),root)).length,7),
 'tags range after collapsing folders':()=>assert.strictEqual(range(menu(ctx.collapseRoot([root,'a']),true),'tags'),'{"first":3,"last":5}'),
 'folder range stops at next top-level section':()=>assert.strictEqual(range(menu([root,'a']),'folder','a'),'{"first":3,"last":5}'),
 'root range includes descendants not tags':()=>assert.strictEqual(range(menu([root,'a'],'true'),'folder',root),'{"first":2,"last":5}'),
 'nested branch range':()=>assert.strictEqual(range(menu([root,'a','b']),'folder','b'),'{"first":4,"last":5}'),
 'selected tag not same-id folder':()=>assert.strictEqual(range(menu([root,'a'],true),'selected','','',false,'a'),'{"first":7,"last":7}'),
 'selected favorite not all':()=>assert.strictEqual(range(menu(),'selected','','',true),'{"first":1,"last":1}'),
 'missing branch safe':()=>assert.strictEqual(range(menu(),'folder','missing'),'null'),
 'already visible no jump':()=>assert.strictEqual(target(25,250,10,1,3),25),
 'last visible expands down':()=>assert.strictEqual(target(0,250,10,4,6),100),
 'long branch aligns header':()=>assert.strictEqual(target(0,250,20,4,15),200),
 'branch above current view':()=>assert.strictEqual(target(200,250,12,1,2),50),
 'short list cannot scroll':()=>assert.strictEqual(target(100,250,4,1,3),0),
 'collapse clamps old position':()=>assert.strictEqual(target(400,250,7),100),
 'negative overshoot clamps':()=>assert.strictEqual(target(-20,250,10),0),
 'large tags first children visible':()=>assert.strictEqual(target(350,250,30,3,29),150),
 'tags after collapsed tree reset offset':()=>assert.strictEqual(target(400,250,6,3,5),50),
 'fractional viewport reveals whole child':()=>assert.strictEqual(target(0,225,10,3,5),75),
 'no reveal preserves offset':()=>assert.strictEqual(target(70,250,10),70),
 'zero height safe':()=>assert.strictEqual(target(40,0,10,3,4),40)
};
for(const [name,fn] of Object.entries(cases)){fn();console.log('PASS '+name)}
console.log('SCOPE_SCROLL_TEST_OK '+Object.keys(cases).length+'/'+Object.keys(cases).length);
