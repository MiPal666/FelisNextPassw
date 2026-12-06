// Run on a development host: node tests/test_folders.js
const fs = require('fs'), vm = require('vm'), assert = require('assert');
const ctx = vm.createContext({});
vm.runInContext(fs.readFileSync(require('path').join(__dirname, '../folders.js'), 'utf8'), ctx);
const root = ctx.rootId;
const folders = [
  {id:'a',label:'Network',parentId:root}, {id:'b',label:'Personal',parentId:root},
  {id:'c',label:'Servers',parentId:'a'}, {id:'d',label:'Servers',parentId:'b'},
  {id:'e',label:'Empty',parentId:'c'}, {id:'cycle',label:'Cycle',parentId:'cycle'},
  {id:'orphan',label:'Orphan',parentId:'missing'}
];
const records = [
  {label:'Alpha',username:'root',url:'example.org',favorite:true,folderId:'c'},
  {label:'Beta',username:'root',url:'example.net',favorite:false,folderId:'d'},
  {label:'Gamma',username:'admin',url:'example.com',favorite:true,folderId:root},
  {label:'Zeta',username:'root',url:'example.org',favorite:false,folderId:'c'}
];
const arr = (x,k) => JSON.stringify(Array.from(x,v=>v[k]));
function eq(a,b){assert.strictEqual(a,b);}
const cases = {
 'root children':()=>eq(arr(ctx.children(folders,root),'id'),'["a","b"]'),
 'nested children':()=>eq(arr(ctx.children(folders,'a'),'id'),'["c"]'),
 'root label':()=>eq(ctx.path(folders,root),'Root folder'),
 'full path':()=>eq(ctx.path(folders,'e'),'Network / Servers / Empty'),
 'same label distinct path':()=>eq(ctx.path(folders,'d'),'Personal / Servers'),
 'missing folder':()=>eq(ctx.path(folders,'missing'),null),
 'cycle':()=>eq(ctx.path(folders,'cycle'),null),
 'orphan':()=>eq(ctx.path(folders,'orphan'),null),
 'all records':()=>eq(ctx.filtered(records,'',false,false,'').length,4),
 'direct folder membership':()=>eq(arr(ctx.filtered(records,'',false,false,'c'),'label'),'["Alpha","Zeta"]'),
 'root only':()=>eq(arr(ctx.filtered(records,'',false,false,root),'label'),'["Gamma"]'),
 'empty folder':()=>eq(ctx.filtered(records,'',false,false,'e').length,0),
 'folder search':()=>eq(arr(ctx.filtered(records,'ROOT',false,true,'c'),'label'),'["Zeta","Alpha"]'),
 'favorites override stale folder':()=>eq(arr(ctx.filtered(records,'',true,false,'c'),'label'),'["Alpha","Gamma"]'),
 'all favorites':()=>eq(arr(ctx.filtered(records,'',true,false,''),'label'),'["Alpha","Gamma"]'),
 'collapsed default':()=>eq(arr(ctx.scopes(folders),'id'),JSON.stringify(['','',root])),
 'root expanded':()=>eq(arr(ctx.scopes(folders,[root]),'id'),JSON.stringify(['','',root,'a','b'])),
 'single branch expanded':()=>eq(arr(ctx.scopes(folders,[root,'a']),'id'),JSON.stringify(['','',root,'a','c','b'])),
 'deep branch expanded':()=>eq(arr(ctx.scopes(folders,[root,'a','c','b']),'id'),JSON.stringify(['','',root,'a','c','e','b','d'])),
 'scope depths':()=>eq(arr(ctx.scopes(folders,[root,'a','c','b']),'depth'),'[0,0,0,1,2,3,1,2]'),
 'favorites mode only':()=>eq(arr(ctx.scopes(folders,[root]),'favorite'),'[false,true,false,false,false]'),
 'empty tree':()=>eq(ctx.scopes([]).length,3),
 'new server folder appears':()=>eq(ctx.scopes(folders.concat({id:'new',label:'New',parentId:root}),[root]).slice(-1)[0].id,'new'),
 'root is selectable':()=>eq(ctx.scopes(folders)[2].id,root),
 'root label in menu':()=>eq(ctx.scopes(folders)[2].label,'Folders'),
 'root expands only with children':()=>{eq(ctx.scopes(folders)[2].branch,true);eq(ctx.scopes([])[2].branch,false)},
 'leaf has no arrow':()=>eq(ctx.scopes(folders,[root,'a','c']).find(x=>x.id==='e').branch,false),
 'toggle branch immutably':()=>{let before=[root];eq(JSON.stringify(ctx.toggleBranch(before,'a')),JSON.stringify([root,'a']));eq(JSON.stringify(before),JSON.stringify([root]))},
 'collapse branch hides descendants':()=>eq(arr(ctx.scopes(folders,ctx.toggleBranch([root,'a','c'],'a')),'id'),JSON.stringify(['','',root,'a','b'])),
 'collapse root hides all descendants':()=>eq(ctx.scopes(folders,ctx.toggleBranch([root,'a'],root)).length,3),
 'reveal selected ancestors':()=>eq(JSON.stringify(ctx.revealSelection(folders,[],'e')),JSON.stringify(['c','a',root])),
 'unknown selection not expanded':()=>eq(JSON.stringify(ctx.revealSelection(folders,[],'missing')),'[]'),
 'recursive search parent':()=>eq(arr(ctx.filtered(records,'root',false,false,'a',folders),'label'),'["Alpha","Zeta"]'),
 'recursive search root':()=>eq(arr(ctx.filtered(records,'root',false,false,root,folders),'label'),'["Alpha","Beta","Zeta"]'),
 'recursive search root includes direct records':()=>eq(arr(ctx.filtered(records,'admin',false,false,root,folders),'label'),'["Gamma"]'),
 'search excludes sibling branch':()=>eq(arr(ctx.filtered(records,'root',false,false,'b',folders),'label'),'["Beta"]'),
 'clearing search returns direct contents':()=>eq(ctx.filtered(records,'   ',false,false,'a',folders).length,0),
 'recursive descending':()=>eq(arr(ctx.filtered(records,'root',false,true,'a',folders),'label'),'["Zeta","Alpha"]'),
 'favorites search remains global':()=>eq(arr(ctx.filtered(records,'root',true,false,'b',folders),'label'),'["Alpha"]'),
 'cycle safe':()=>eq(ctx.inSubtree(folders,'cycle','a'),false),
 'orphan not in root subtree':()=>eq(ctx.inSubtree(folders,'orphan',root),false),
 'recursive search direct and descendants':()=>{let rs=records.concat({label:'ZZ',username:'root',url:'',folderId:'a'});eq(arr(ctx.filtered(rs,'root',false,false,'a',folders),'label'),'["Alpha","Zeta","ZZ"]')},
 'renamed folder':()=>eq(ctx.path(folders.map(f=>f.id==='a'?{...f,label:'LAN'}:f),'c'),'LAN / Servers')
};
for(const [name,fn] of Object.entries(cases)){fn();console.log('PASS '+name)}
console.log('FOLDER_TEST_OK '+Object.keys(cases).length+'/'+Object.keys(cases).length)
