const fs = require('fs'), vm = require('vm'), assert = require('assert');
const ctx = vm.createContext({});
vm.runInContext(fs.readFileSync(require('path').join(__dirname, '../folders.js'), 'utf8'), ctx);
const root = ctx.rootId;
const folders = [{id:'a',label:'Network',parentId:root},{id:'b',label:'Servers',parentId:root}];
const tags = [{id:'a',label:'Network'},{id:'t2',label:'Network'},{id:'t3',label:'Unused'}];
const rows = [
 {label:'Alpha',username:'root',url:'example.org',favorite:true,folderId:'a',tagIds:['a','t2']},
 {label:'Beta',username:'admin',url:'example.net',favorite:false,folderId:'b',tagIds:['a']},
 {label:'Gamma',username:'root',url:'example.com',favorite:true,folderId:root,tagIds:['t2']},
 {label:'Zeta',username:'root',url:'example.net',favorite:false,folderId:'a',tagIds:[]}
];
const names = (xs)=>Array.from(xs,x=>x.label).join(',');
const filter = (id,q='',desc=false,fav=false,folder='')=>ctx.filtered(rows,q,fav,desc,folder,folders,id);
const menu = (open=false,expanded=[])=>ctx.allScopes(folders,expanded,tags,open);
const cases = {
 'collapsed tags by default':()=>assert.strictEqual(menu().length,4),
 'tag header is branch':()=>assert.strictEqual(menu()[3].branch,true),
 'open tags':()=>assert.strictEqual(menu(true).length,7),
 'empty tag visible':()=>assert.strictEqual(menu(true)[6].label,'Unused'),
 'empty tag results':()=>assert.strictEqual(filter('t3').length,0),
 'same label distinct IDs':()=>assert.strictEqual(names(filter('t2')),'Alpha,Gamma'),
 'tag across folders':()=>assert.strictEqual(names(filter('a')),'Alpha,Beta'),
 'tag search':()=>assert.strictEqual(names(filter('a','ROOT')),'Alpha'),
 'tag search URL':()=>assert.strictEqual(names(filter('a','example.net')),'Beta'),
 'tag descending':()=>assert.strictEqual(names(filter('a','',true)),'Beta,Alpha'),
 'tag overrides stale folder/favorite':()=>assert.strictEqual(names(filter('a','',false,true,'b')),'Alpha,Beta'),
 'tag and folder IDs stay distinct':()=>{const entries=menu(true,[root]); assert.strictEqual(entries.filter(x=>ctx.isSelected(x,'',false,'a')).length,1); assert.strictEqual(entries.filter(x=>ctx.isSelected(x,'a',false,''))[0].tagId,undefined)},
 'select favorite after tag':()=>assert.strictEqual(menu(true).filter(x=>ctx.isSelected(x,'',true,'')).length,1),
 'header never selected':()=>assert.strictEqual(ctx.isSelected(menu()[3],'',false,''),false),
 'tag rename keeps selection ID':()=>assert.strictEqual(ctx.tagLookup([{id:'a',label:'LAN'}],'a').label,'LAN'),
 'deleted tag lookup':()=>assert.strictEqual(ctx.tagLookup(tags,'gone'),null),
 'refresh new tag appears':()=>assert.strictEqual(ctx.allScopes(folders,[],tags.concat({id:'new',label:'New'}),true).slice(-1)[0].tagId,'new'),
 'independent folder and tag expansion':()=>assert.strictEqual(menu(true,[root]).length,9),
 'missing membership safe':()=>assert.strictEqual(ctx.containsTag(undefined,'a'),false),
 'no tags on server':()=>assert.strictEqual(ctx.allScopes(folders,[],[],false)[3].branch,false)
};
for(const [name,fn] of Object.entries(cases)){fn();console.log('PASS '+name)}
console.log('TAG_TEST_OK '+Object.keys(cases).length+'/'+Object.keys(cases).length);
